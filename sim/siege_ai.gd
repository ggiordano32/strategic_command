extends RefCounted
## Battle AI on settlement maps (sim/mapgen.gd city maps). Like the field
## AI it only queues the orders a player can give, and its memory lives in
## hashed sim arrays (ai_phase / ai_t / ai_gate per side, u_ai / u_ai_t /
## u_ai_x / u_ai_y per unit).
##
## Attackers (each army once a second, units once a second staggered):
##   approach  the army forms up out of the wall archers' reach facing the
##             gate it goes for (ai_gate: the weakest and nearest, a gate
##             already open or broken first); batteries move to 165 m from
##             it and shoot it; archers stand 110 m out and shoot the men on
##             the walls; with no working battery (or after two minutes of
##             bombardment, or once the batteries are empty) the heaviest
##             foot units hack at the gate; everyone else waits.
##   assault   once a gate is open or broken (or the town has no walls),
##             the foot go in: each attacks a defender unit within 45 m
##             (at the plaza while it is still contested: the nearest
##             defender off the walls anywhere), otherwise makes for the plaza (an open town is entered by
##             its streets, the units shared out over them); archers follow
##             to the breach; cavalry stays outside, riding only at
##             defenders outside the walls, until the defenders break.
##   pursue    the defenders are broken: cavalry rides down the routers.
##   all out    with no foot left, cavalry and missile troops storm too;
##             four minutes into the assault every unit goes in; and
##             when fewer than 10 defenders have died (a gate's 100 hp
##             counting as one) in 2.5 minutes, every attacking unit storms (hunting the nearest
##             defender anywhere) if the attackers still have 1.2x the
##             defenders' strength off the walls, else they withdraw; all
##             out and still nothing for 5 more minutes: they withdraw
##             unless 1.5x stronger.
##   The army withdraws as in the field when the battle is clearly lost.
## Defenders (never withdraw):
##   wall      units on the walls stand and shoot (fire at will).
##   gate      the foot unit inside each gate holds it: it attacks attackers
##             that come within 25 m of the gate's inside, else returns.
##   reserve   the rest hold the plaza and the main street: they attack
##             attackers inside the settlement within 140 m of their post,
##             and go back to it when there are none (until the layout).
##   layout    (S_MOUTH, docs/AI.md 16) once the attacked gate is read from
##             the field (_read_gate: batteries' and the ram's targets,
##             ladders, attacking foot massing before it; Easy: only once it
##             is hit), the reserve's foot and that gate's guard stack up in
##             its inner mouth (A_MOUTH: the front across the gateway's
##             inner end facing out, the rest behind it; they fight
##             attackers who come out of the gateway), the riders and the
##             stack's tail hold the plaza (A_PLAZA: they attack attackers
##             reaching it), the guards of quiet gates join the stack (a
##             rider or a small guard stays as the token; a second attack
##             gets a unit back), wall missile units shift over the gate,
##             and a tired front is relieved by the unit behind it.
##   gates     an open gate with attackers within 100 m is closed (with
##             S_SHUT_EMPTY: any open gate with nobody of ours in its mouth,
##             a sally's once it is out; reopened for ours coming back).
##   off wall  wall units whose gate is open or broken, with attackers in
##             the town within 40 m, come down by a stair and fall back to
##             the citadel (or the agora).
##   citadel   where there is one: when the town is lost (attackers within
##             30 m of the citadel's gate, or more attackers than defenders
##             inside the walls) every unit falls back into it (wall units
##             by the stairs) and its gate is shut once they are in (or
##             attackers are within 25 m of it); inside they attack
##             attackers that get in.
## Attackers with the outer gate down and a citadel shut against them: the
## heaviest foot hack at its gate (the batteries shoot it if they reach),
## the rest fight in the town and gather before it.
## Siege equipment and wall towers (docs/AI.md 13), every level:
##   ram       goes at the gate the army goes for (Skilled: waits first for
##             the towers by it to be silenced, at most S_RAM_WAIT) and
##             batters it; it never storms.
##   ladders   against walls of S_LADDER_WALLS or more (any walls without
##             working artillery), S_LADDER_AFTER into the approach or once
##             the gate is below 85 %, the S_LADDER_UNITS heaviest foot units
##             carrying ladders climb the land wall within 140 m of that gate
##             where it is weakest (metres from the gate + S_LADDER_DEF_W per
##             defender on the walls within 40 m, x 60 per working tower
##             within 60 m; one unit a stretch); once up they go down into
##             the town to the inside of the nearest closed gate and unbar it.
##   batteries shoot the towers within S_COUNTER_BAT of the gate first.
##   carried   batteries whose crews carry the engines (scorpions, row field
##             "carried") come up to S_LART_PCT of their own range from the
##             gate (no closer than the others' line, S_ART_OUT) and shoot
##             the wall's men within S_LART_WALL_R of it, nearest the gate
##             first (none in reach: the gate); Easy (S_LART_PCT 0) leaves
##             them where they stand, firing at will. They never count as
##             the battery that batters the gate (_art_ready).
##   towers    (defenders) shoot the ram, then batteries, then men at a gate
##             or on the ladders, in reach (S_TOWER_FOCUS), else at will.
##   reply     (defenders, S_ESC_REPLY) a reserve foot unit goes up onto a
##             stretch where attackers climb or stand, and fights them.
##   under fire (defenders, West street posts, S_DEF_ZONE / S_DEF_FIRE,
##             docs/AI.md 41) posts at the start out of the reach of guns at
##             the attackers' deployment zone's front, the units placed at
##             them in the deployment; a unit shot by shooters standing in the
##             field answers from a building (muskets), charges them (pikes
##             and shock foot within a charge's reach, none of their horse or
##             pikes beside them; A_DCHARGE, then back) or falls back along
##             its street out of their reach or sight (its new post).
## With a working ram, the foot do not hack at the gate.
## Profiles: the distances, times and ratios above are knobs of the side's
## skill / personality profile (sim/ai_profile.gd, the S_* knobs and the
## field AI's shared ones), read as kn[AP.X] with kn = AP.of(sim, side).
## Easy: hacks at the nearest gate with everything from the start (no
## bombardment first), storming foot run after routers (M_CHASE), reserves
## react late (and sometimes a think later still: M_LATE_FLANK), gates are
## closed late and
## sometimes not at all (M_GATE_OPEN), wall units come down late and the
## citadel is taken only when attackers inside outnumber the defenders
## twice (S_CIT_OUTNUMBER_PCT); attackers may withdraw early (M_EARLY_WD).

const FM := preload("res://sim/fixed_math.gd")
const UT := preload("res://sim/unit_types.gd")
const BattleAI := preload("res://sim/battle_ai.gd")
const MapGen := preload("res://sim/mapgen.gd")
const AP := preload("res://sim/ai_profile.gd")
const ShipAI := preload("res://sim/ship_ai.gd")

const M := 1024

const U_READY := 0
const U_ROUTING := 1
const U_DESTROYED := 2
const O_NONE := 0
const O_MOVE := 1
const O_ATTACK := 2
const O_WITHDRAW := 3
const ORDER_ATTACK := 2
const ORDER_FIRE := 5
const ORDER_SKIRMISH := 6
const ORDER_WITHDRAW_ALL := 8
const ORDER_REFILL := 10
const ORDER_GATE := 11
const GATE_OPEN := 0
const GATE_CLOSED := 1
const GATE_BROKEN := 2

# BattleSim's siege values (u_stair while going up ladders; siege
# equipment kinds and states, its orders).
const ST_LADDER := 4
const ST_LADDER_GO := 5
const EQ_LADDERS := 1
const EQ_POLES := 10    # (native siege: the scaling poles, taken up as ladders)
const EQ_RAM := 2
const EQ_TOWER := 4
const EQ_MANTLET := 9
const TOWER_WALLS := 2  # (BattleSim.EQ_WALLS of the siege tower)
const WALL_TOWER_SHOT := -100000  # u_ai_y of a wall unit told to shoot at a siege tower's crew (less its index)
const Q_GROUND := 0
const Q_CARRIED := 1
const Q_PLANTED := 2
const Q_WRECKED := 3
const ORDER_PICKUP := 14
const ORDER_DROP := 15
const ORDER_STANCE := 24
const STANCE_LINE := 0
const STANCE_HOLD := 2
const STREET_COVER_LINE := 1  # (BattleSim.STREET_COVER_LINE: t_street of the rows whose mel_street is "cover_line")
## The doctrine in streets, piece 4b (2026-11-28; docs/AI.md 97): a street defender of a cover_line row (musketeers and
## their like) keeps the Line stance at its strongpoint, so it fights from the corners with an enemy in range
## (BattleSim._street_shot) and forms across the street when charged (BattleSim._street_form); every other line row
## gets Hold street as before. 0: every line row on Hold (the order before; static: tests and probes switch it).
static var SP_SHOT_LINE := 1
## Street fighting (C7; West rows in an open town, not Easy): skirmishers
## hold strongpoints this far in from the street mouth nearest the
## attackers (% of the way to the plaza; the next one at the same mouth
## SP_STEP further in), line units Hold street behind them at SP_LINE_PCT;
## attacking line units wait SP_WAIT_R off a strongpoint until it is worn
## down (SP_WORN % of its men left, or disordered).
const SP_COVER_PCT := 30
const SP_LINE_PCT := 40       # (balance T: 60; 40 / 50 / 60 gave 69 / 12 / 31 % attacker wins in the equal-force open towns)
const SP_STEP := 15
const SP_WAIT_R := 70 * M
const SP_WORN := 60
const SP_WAIT_T := 900       # ... at most this long a strongpoint (ticks: 90 s), then in at the run (docs/AI.md 31)
const SP_FIRE_PCT := 5       # ... or at once when it loses this % of its men within a SP_FIRE_T mark while waiting
const SP_FIRE_T := 200       # ... (ticks: 20 s)
const SP_BAND_T := 900       # a West town with no works (walls 0): the attacking musket lines stand off (out of reach) this long into the assault, then go in
const SP_LAT_STEP := 6 * M      # a skirmisher's strongpoint: candidates this far apart across the street line ...
const SP_LAT_N := 3              # ... this many each side (_sp_cover)
const SP_COVER_R := 10 * M       # ... scored by the cover cells this near
const SP_COVER_FAR := 2          # ... less this per SP_LAT_STEP from the plain point
const SP_COVER_DIR_W := 10       # ... plus this per step of cover facing the street mouth (S_COVER_DIR: heavy 2, light 1; docs/AI.md 66)
const S_LOF_PUSH := 40 * M       # S_LOF_PICK: a storming shooter counts a defender it has no line of fire to this much farther (docs/AI.md 66)
const FORT_ANSWER_PUSH := 20 * M  # S_FORT_ANSWER: a storming shooter counts a fort wall unit in its reach and line this much farther than a street defender (docs/AI.md 72)
const SUPP_PULL := 20 * M        # suppression: storming foot count a pinned defender this much nearer (docs/AI.md 69, SUPP_FLANK_PCT on)
const S_LOF_STEP_EVERY := 30     # S_LOF_STEP: a defender with no line looks for its step at most this often (ticks)
const SP_PAL_COVER_PCT := 30    # ... in a town with works (West walls 1-2: the fort, the palisade) skirmishers this far in ...
const SP_PAL_LINE_PCT := 80     # ... and line units this far (defence in depth; balance T, measured: 44 / 38 % attacker wins)
const S_BEATEN_TOWN_PCT := 25  # attackers in an open campaign town (a plan map, no outer gates) withdraw below this % of their start (and weaker; AP.S_BEATEN_PCT elsewhere)
const S_ROME_STACK := 4  # a walled Rome town on its plan: the street stack behind the breached gate holds at most this many units, the rest (not fighting) hold the plaza (Rome walls pass, docs/AI.md 33)
const SP_RUN_R := 30 * M   # a West defender further than this from its street post goes there at the run (balance T)
## The defending post under musket fire (docs/AI.md 41, 2026-10-27; West street
## defenders, Average and Skilled: AP.S_DEF_ZONE, AP.S_DEF_FIRE).
const DF_ZONE_PAD := 15 * M   # a street post at the start stands beyond the attackers' longest gun range + this from their deployment zone ...
const DF_ZONE_STEP := 5       # ... moved toward the plaza in steps of this % of the mouth-to-plaza way ...
const SP_PCT_MAX := 95        # ... at most this far in (the plaza's edge)
const DF_HIT_T := 150         # a defender hit by a missile within this (ticks: 15 s, more than a musket's 12 s reload) is under fire ...
const DF_PAD := 15 * M        # ... and out of a shooter's reach beyond its range + this (or out of its sight)
const DF_OCC_R := 40 * M      # a musket line under fire answers from the building nearest its post within this
const DF_CHARGE_PCT := 150    # a pike or shock unit charges shooters within its run over this % of their reload (pike 3.0 m/s x 12 s x 150 % = 55 m)
const DF_RELOAD_MAX := 120    # ... (a reload counted at most this: ticks, a musket's 12 s; a gun's long reload is no licence to charge across the field)
const DF_CHARGE_MEN := 50     # ... with this % of its men or more ...
const DF_GUARD_R := 45 * M    # ... and no enemy horse or pike within this of them
const DF_CHARGE_T := 450      # a charge not in contact after this (ticks: 45 s) goes back to its post
const DF_FB_STEP := 8 * M     # falling back: points this far apart along the post-to-plaza way ...
const DF_FB_N := 24           # ... at most this many (192 m), then the plaza
## Archers walk in to lob over the wall (docs/AI.md 56, 2026-11-02; AP.S_LOB_PCT,
## Average and Skilled): the stand keeps out of the gate's lane, off the side's
## siege equipment and away from wall shooters that would outshoot the side's
## lobbers.
const LOB_LANE := 15 * M      # a stand in front of the attacked gate (out to S_COVER_OUT) keeps this far off its axis (the ram's and the hackers' lane) ...
const LOB_MAX_PCT := 95       # ... and, moved off it, stays within this % of the lobbed range of its target (else the post)
const LOB_EQ_R := 20 * M      # no stand within this of the side's planted ladders / poles or its siege towers
const LOB_ODDS := 2           # no stand in the reach of enemy wall shooters (range_vs + DF_PAD) with men x this above the side's lobbers' men
## The West harbour fort (slice 2c; docs/AI.md 29, 58): the attackers storm the
## fort as well as taking the town round it only with a way in of their own
## (guns, a ram, ladders or poles), and only when the fort holds FORT_STORM_PCT %
## or more of the defenders' strength or they are as strong as all the defenders
## by their kit's edge (_fort_need: AP.S_FORT_GUN_PCT / S_FORT_RAM_PCT /
## S_FORT_POLES_PCT; FORT_STORM_ODDS for every kit as built in slice 2c, Easy's);
## else they take the town and leave the fort be (the town taken wins the
## battle; a storm goes on past it under AP.S_FORT_PRESS). The defenders shut
## the fort's gate once an attacker is within FORT_SHUT_R of it.
const FORT_STORM_PCT := 35
const FORT_STORM_ODDS := 250
const FORT_SHUT_R := 45 * M
const FORT_FOLLOW_R := 90 * M   # storming the fort: storming foot this near a planted ladder set climb it too
const FORT_SALLY_APP := 30 * M  # the fort's sally (forts leftovers): attackers this far beyond the plaza's capture box hold its approach
const FORT_BACK_R := 60 * M     # ... the sally goes back up when attackers bring a ram or ladders this near the fort's gate
## Fighting from buildings (slice 2c; docs/AI.md 29): a West musket line's
## street post becomes the building nearest it (its door step within
## SP_OCC_R) with SP_OCC_MIN firing places or more: it holds that building.
const SP_OCC_R := 24 * M
const SP_OCC_MIN := 10
const SP_OCC_MAX := 1            # ... at most this many of its units hold buildings
const OCC_STORM_PULL := 30 * M   # attacking foot count a held house this much nearer (they clear it first, at the door) ...
const OCC_SHOOT_PUSH := 40 * M   # ... attacking shooters a unit at windows this much farther (men in the open first)
const ORDER_OCCUPY := 25
const AT_HAND_FAR := 20 * 1024    # an attacking unit fighting while its target is this far off (box to box) ...
const AT_HAND_NEAR := 4 * 1024    # ... takes on the enemy this near its box instead (_at_hand)
const WD_T := 200                 # the stuck watchdog: ticks stuck (u_stuck) before an order is planned again (_watchdog)
const ORDER_HALT := 3
# The storm's shooters on an attack-move (docs/AI.md 96, AP.S_ADV_HOLD; _storm, _storm_adv).
const ADV_HOLD := 2               # (BattleSim.ADV_HOLD: u_adv of a unit halted on its attack-move)
const ADV_ARRIVE := 15 * 1024     # (BattleSim.ADV_ARRIVE: nearer its march's point than this, the plain order finishes it)
const STORM_ADV_SAME := 6 * 1024  # an attack-move whose point is this near the march's point is not given again
const UNSEEN_T := 60              # a West skirmisher whose attack target went out of sight keeps at it this long (ticks), then picks again (_bound_storm)

# Army phases (ai_phase) on settlement maps.
const SP_APPROACH := 10
const SP_ASSAULT := 11
const SP_PURSUE := 12
const SD_HOLD := 20
const P_WITHDRAW := 3

# Unit modes (u_ai; stat_ai counts them).
const A_WALLU := 20     # defender on a wall
const A_GATE := 21      # defender holding a gate (u_ai_y = gate)
const A_RESERVE := 22   # defender reserve (u_ai_x / u_ai_y = post)
const A_SART := 23      # attacking battery
const A_HACK := 24      # attacker hacking at a gate
const A_COVER := 25     # attacking archers covering the gate
const A_WAIT := 26      # attacking foot waiting for the breach
const A_STORM := 27     # attacking foot in the assault (u_ai_x: 0 to the street mouth, 1 to the plaza)
const A_CAVOUT := 28    # attacking cavalry kept outside
const A_CIT := 29       # defender holding the citadel (u_ai_x / u_ai_y = post)
const A_RAM := 30       # attacking ram
const A_LADDER := 31    # attacking foot going up the ladders (then into the town to unbar a gate)
const A_TOWER := 32     # defending tower engine
const A_ESC := 33       # defender sent up against ladder men (u_ai_y = the attacking unit)
const A_MOUTH := 34     # defender in the stack at the attacked gate's inner mouth (u_ai_x = gate, u_ai_y = place, 0 the front)
const A_PLAZA := 35     # defender holding the plaza (the plaza reserve)
const A_MANTLET := 36   # attacker carrying a mantlet to the screen line (u_ai_x = the mantlet + 1)
const A_FSALLY := 37    # a West fort's sally company (u_ai_x: 0 on the parapets, 1 out, 2 going back up, 3 back for good; u_ai_y = its stretch + 1)
const MANTLET_BEFORE := 2 * 1024  # mantlets stand this far before the front of the unit they screen ...
const MANTLET_OUT := 60 * 1024    # ... or, with none, this far out from the attacked gate
const MANTLET_GAP := 7 * 1024     # ... side by side this far apart
const MANTLET_SET_R := 8 * 1024   # a mantlet on its place's line (this near its distance from the gate) is set



static func think(sim) -> void:
	var tick: int = sim.tick
	var kn0 := AP.of(sim, 0)
	var kn1 := AP.of(sim, 1)
	var unit_period := PackedInt32Array([kn0[AP.UNIT_THINK], kn1[AP.UNIT_THINK]])
	for side in 2:
		if sim.ai_sides[side] != 0 and tick % (kn0 if side == 0 else kn1)[AP.ARMY_THINK] == 0:
			_army(sim, side)
	if sim.ai_sides[0] == 0 and sim.ai_sides[1] == 0:
		return
	var local := [0, 0]
	for u in sim.n_units:
		var side: int = sim.u_side[u]
		var k: int = local[side]
		local[side] = k + 1
		if sim.ai_sides[side] == 0 or sim.u_state[u] != U_READY:
			if sim.ai_sides[side] != 0 and sim.u_amok[u] != 0 and (k + tick) % unit_period[side] == 0:
				BattleAI.amok_think(sim, u)  # (docs/AI.md 19)
			continue
		if (k + tick) % unit_period[side] != 0:
			continue
		if sim.ai_phase[side] == P_WITHDRAW or sim.u_order[u] == O_WITHDRAW:
			continue
		if sim.u_hand[u] >= 0:
			continue  # a war dog pack (the settlement AI never releases one: docs/AI.md 21)
		var kn := kn0 if side == 0 else kn1
		if sim.shp_on != 0 and sim.u_ship[u] >= 0:
			if ShipAI.think(sim, u, kn):
				continue  # (a ship's hull, or her landing party on its way in: docs/AI.md 62)
			if side == sim.city_def and sim.u_ai[u] == 0:
				_classify_defender(sim, u)  # (a party landed after the army's first think: it holds where it landed)
			elif side != sim.city_def and sim.ai_phase[side] != P_WITHDRAW:
				# (an attacking party ashore storms from where it landed: for the plaza by the nearest way, not round
				# to the army's street mouths)
				if sim.u_ai[u] != A_STORM:
					BattleAI._set_mode(sim, u, A_STORM)
					sim.u_ai_x[u] = 1
				_storm(sim, u)
				continue
		if BattleAI.is_char(sim, u):
			# A hero or agent (docs/AI.md 27): the attackers' keep with their
			# field; the defenders' stand where they were placed.
			BattleAI.char_think(sim, u, kn, side != sim.city_def)
			continue
		if BattleAI.is_wagon(sim, u):
			BattleAI.wagon_think(sim, u, kn)  # (docs/AI.md 18)
			continue
		if sim.u_cls[u] == UT.CLS_MISSILE and sim.n_eq > 0 and BattleAI.resupply(sim, u, kn):
			continue
		# Engines whose crew broke or died (an attacking battery shot off, a
		# battery of the field army inside): a missile unit of that side out of
		# ammunition and out of the fight takes them up (BattleAI._take_engines,
		# ENGINE_TAKE_R) as in the field (docs/AI.md 25).
		if sim.u_cls[u] == UT.CLS_MISSILE and sim.u_ammo[u] <= 0 and sim.n_eg > 0 and sim.u_wall[u] == 0 \
				and BattleAI._take_engines(sim, u):
			continue
		if sim.obs_on != 0 and _watchdog(sim, u, unit_period[side]):
			continue
		if sim.u_ai[u] == A_CIT:
			_cit_hold(sim, u)  # (before _skirm_back: a citadel unit is not left to fall back out of the citadel)
		if _skirm_back(sim, u):
			continue  # (falling back from a threat by the sim's skirmish rule: no order over it)
		if BattleAI.supp_fallback(sim, u, kn):
			continue  # (pinned: to cover, and stands there while suppressed: docs/AI.md 69)
		if side == sim.city_def:
			_defender(sim, u)
		else:
			_attacker(sim, u)
		if sim.spec_kind(u) >= 0 and sim.u_gtarget[u] < 0:
			BattleAI.ammo_pick(sim, u, kn)  # (docs/AI.md 18)


# ------------------------------------------------------------ army level ---

static func _army(sim, side: int) -> void:
	var phase: int = sim.ai_phase[side]
	if phase == P_WITHDRAW:
		return
	var kn := AP.of(sim, side)
	if side == sim.city_def:
		if phase != SD_HOLD:
			sim.ai_phase[side] = SD_HOLD
			sim.ai_t[side] = sim.tick
			for u in sim.n_units:
				if sim.u_side[u] == side and sim.u_state[u] == U_READY and not BattleAI.is_char(sim, u):
					_classify_defender(sim, u)
		_close_gates(sim, side)
		if sim.sg_on != 0 and kn[AP.S_ESC_REPLY] != 0:
			_esc_reply(sim, side)
		if sim.fort_on != 0:
			if kn[AP.S_FORT_FALLBACK] != 0:
				_fort_fallback(sim, side, kn)
			_fort_gates(sim, side)
		elif sim.cit_r > 0:
			_citadel(sim, side)
		if kn[AP.S_MOUTH] != 0 and sim.ai_cit[side] != 1:
			_layout(sim, side, kn)  # (in the citadel: the town is lost)
		if kn[AP.SK_MEM] != 0:
			_sk_defend(sim, side, kn)
		if sim.ai_cit[side] != 1:
			_plug_breaches(sim, side, kn)
		if sim.amph_on != 0 and kn[AP.R_HARBOUR] != 0:
			_harbour_def(sim, side)
		return
	# Attackers. Clearly lost: withdraw (as in the field).
	var own := BattleAI._strength(sim, side)
	var foe := BattleAI._strength(sim, 1 - side)
	var beaten: int = kn[AP.S_BEATEN_PCT]
	if sim.n_outer == 0 and int(sim.map_info.get("city", {}).get("tp", 0)) == 1:
		beaten = mini(beaten, S_BEATEN_TOWN_PCT)  # (an open campaign town: they press on; balance pass on plan maps)
	if sim.tick > kn[AP.WD_MIN_TICK] and foe > 0 and (own * 100 < foe * kn[AP.WD_FOE_PCT] \
			or (own * 100 < BattleAI._start_strength(sim, side) * beaten and own < foe)):
		sim.queue_order({"tick": sim.tick, "type": ORDER_WITHDRAW_ALL, "side": side,
			"player": BattleAI.AI_PLAYER_BASE + side, "seq": 9000})
		sim.ai_phase[side] = P_WITHDRAW
		sim.ai_t[side] = sim.tick
		sim.stat_ai[8] += 1
		return
	# Mistake: giving up while still in the fight (once a battle).
	if kn[AP.WD_EARLY_PCT] > 0 and sim.tick > kn[AP.WD_MIN_TICK] and foe > 0 and own * 100 < foe * kn[AP.WD_EARLY_PCT] \
			and BattleAI._mistake_once(sim, side, AP.M_EARLY_WD, kn):
		BattleAI.withdraw_all(sim, side, 9000)
		return
	if phase < SP_APPROACH:
		phase = SP_APPROACH
		sim.ai_t[side] = sim.tick
	# Stall watch: defenders killed and gate damage so far (the attack's
	# progress; its own losses are not).
	var prog := 0
	for u in sim.n_units:
		if sim.u_side[u] != side:
			prog += sim.u_killed[u]
	for g in sim.n_gates:
		prog += (sim.g_hp0[g] - sim.g_hp[g]) / 10000
	for sg in sim.ws_hp.size():
		prog += (sim.ws_hp0[sg] - sim.ws_hp[sg]) / 10000  # (battering the walls is progress too)
	var stall: int = kn[AP.S_STALL_TICKS]
	if prog >= sim.ai_prog[0] + kn[AP.S_STALL_PROG] or (phase == SP_APPROACH and sim.tick - sim.ai_t[side] < 2 * kn[AP.S_HACK_AFTER]):
		# (The first four minutes of the approach - the batteries setting up
		# and bombarding, then the foot hacking - never count as a stall.)
		sim.ai_prog[0] = maxi(prog, sim.ai_prog[0])
		sim.ai_prog[1] = sim.tick
	elif phase == SP_ASSAULT and sim.tick - sim.ai_t[side] > kn[AP.S_ASSAULT_ALL] and sim.ai_prog[2] == 0:
		sim.ai_prog[2] = 1  # four minutes into the assault: everything goes in
	elif sim.tick - sim.ai_prog[1] > stall and (sim.ai_prog[2] == 0 \
			or sim.tick - sim.ai_prog[1] > 2 * stall):
		var foe_g := _ground_strength(sim, 1 - side)
		if sim.ai_prog[2] == 0 and own * 100 >= foe_g * kn[AP.S_ALLOUT_PCT]:
			sim.ai_prog[2] = 1  # all out
			sim.ai_prog[1] = sim.tick
		elif sim.ai_prog[2] != 0 and own * 100 >= foe_g * kn[AP.S_KEEP_PCT]:
			sim.ai_prog[1] = sim.tick  # all out and still clearly stronger: keep at it
		else:
			# Too weak, or all out and still nothing for 5 minutes: give up.
			sim.queue_order({"tick": sim.tick, "type": ORDER_WITHDRAW_ALL, "side": side,
				"player": BattleAI.AI_PLAYER_BASE + side, "seq": 9001})
			sim.ai_phase[side] = P_WITHDRAW
			sim.ai_t[side] = sim.tick
			sim.stat_ai[8] += 1
			return
	if not _defenders_standing(sim, side):
		if phase != SP_PURSUE:
			phase = SP_PURSUE
			sim.ai_t[side] = sim.tick
	elif phase == SP_APPROACH:
		var br := _breach(sim, side)
		if br != -1:
			phase = SP_ASSAULT
			sim.ai_t[side] = sim.tick
			sim.ai_gate[side] = br
		elif _wall_breach(sim, side) >= 0:
			# A breach in the walls: an entry like a broken gate (the
			# attacked gate stays the plan's; docs/AI.md 35).
			phase = SP_ASSAULT
			sim.ai_t[side] = sim.tick
		else:
			var g: int = sim.ai_gate[side]
			if g < 0 or sim.g_state[g] != GATE_CLOSED:
				sim.ai_gate[side] = _pick_gate(sim, side)
	sim.ai_phase[side] = phase
	if sim.fort_on != 0 and sim.ai_fort[side] == 0:
		_fort_choice(sim, side)
	if sim.n_eq > 0:
		_assign_equip(sim, side, phase, kn)


## A walled Rome town on its campaign plan (a plan map with outer gates,
## not West): the Rome walls pass's rules (docs/AI.md 33).
static func _rome_plan(sim) -> bool:
	if sim.n_outer == 0:
		return false
	var c: Dictionary = sim.map_info.get("city", {})
	return int(c.get("tp", 0)) == 1 and int(c.get("west", 0)) == 0


## Fighting strength of side's ready units off the walls.
static func _ground_strength(sim, side: int) -> int:
	var s := 0
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_wall[u] == 0 and not BattleAI.is_char(sim, u):
			s += sim.u_alive[u] * UT.stat(sim.u_type[u], "cost")
	return s


## The attackers have no ready foot left.
static func _no_foot(sim, side: int) -> bool:
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and \
				(sim.u_cls[u] == UT.CLS_INF or sim.u_cls[u] == UT.CLS_PIKE) and not BattleAI.is_char(sim, u):
			return false
	return true


## Any ready defender unit off the walls (or the plaza not yet theirs).
static func _defenders_standing(sim, side: int) -> bool:
	for u in sim.n_units:
		if sim.u_side[u] != side and sim.u_state[u] == U_READY and sim.u_wall[u] == 0 and not BattleAI.is_char(sim, u):
			return true
	return false


## A gate the assault can go through now: an open or broken one (nearest
## the army), -2 for a town without walls, -1 none.
static func _breach(sim, side: int) -> int:
	if sim.n_outer == 0:
		return -2
	var c := _army_centre(sim, side)
	var best := -1
	var best_d := 0
	for g in sim.n_gates:
		if sim.g_state[g] == GATE_CLOSED or sim.g_cit[g] != 0:
			continue
		var d := BattleAI._d(sim.g_ox[g] - c.x, sim.g_oy[g] - c.y)
		if best < 0 or d < best_d:
			best = g
			best_d = d
	return best


## Gate to break: the weakest and nearest (hit points count 4 m per 100 hp).
static func _pick_gate(sim, side: int) -> int:
	var c := _army_centre(sim, side)
	var hp_w := AP.of(sim, side)[AP.S_GATE_HP_W]
	var best := -1
	var best_s := 0
	for g in sim.n_gates:
		if sim.g_state[g] != GATE_CLOSED or sim.g_cit[g] != 0:
			continue
		var s: int = BattleAI._d(sim.g_ox[g] - c.x, sim.g_oy[g] - c.y) / M + sim.g_hp[g] / 100 * hp_w / 100
		if best < 0 or s < best_s:
			best = g
			best_s = s
	return best


static func _army_centre(sim, side: int) -> Vector2i:
	var sx := 0
	var sy := 0
	var n := 0
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY:
			sx += sim.u_cx[u] * sim.u_alive[u]
			sy += sim.u_cy[u] * sim.u_alive[u]
			n += sim.u_alive[u]
	if n == 0:
		return Vector2i(sim.field_w / 2, sim.field_h / 2)
	return Vector2i(sx / n, sy / n)


## Defenders shut an open gate when attackers come near (if nobody is in it).
## S_SHUT_EMPTY: also any open gate with no unit of ours in its mouth, a
## sally's gate once the party is out (and reopened for units of ours back
## at it, no sally out and no attacker close).
static func _close_gates(sim, side: int) -> void:
	var any := -1
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY:
			any = u
			break
	if any < 0:
		return
	var kn := AP.of(sim, side)
	var close_r := kn[AP.S_CLOSE_R]
	var shut_empty: bool = kn[AP.S_SHUT_EMPTY] != 0
	for g in sim.n_gates:
		if sim.g_cit[g] != 0:
			continue
		var sally: bool = kn[AP.SK_SALLY_R] > 0 and BattleAI._sd(sim, side, AP.SD_SALLY) == g + 1
		if sim.g_state[g] == GATE_CLOSED:
			if shut_empty and not sally and _ours_at_gate(sim, side, g) \
					and _attackers_near(sim, side, sim.g_ox[g], sim.g_oy[g], 20 * M) == 0:
				sim.queue_order({"tick": sim.tick, "type": ORDER_GATE, "unit": any, "gate": g, "on": 0,
					"player": BattleAI.AI_PLAYER_BASE + side, "seq": 8000 + g})
			continue
		if sim.g_state[g] != GATE_OPEN:
			continue
		if sally:
			if shut_empty and not _in_mouth(sim, side, g, true):
				_shut(sim, side, any, g)  # behind the sally
			continue  # our sally is out through it
		if shut_empty and not _in_mouth(sim, side, g, false):
			_shut(sim, side, any, g)  # nobody of ours in its mouth
			continue
		for o in sim.n_units:
			if sim.u_side[o] == side or sim.u_state[o] != U_READY:
				continue
			if BattleAI._d(sim.u_cx[o] - sim.g_x[g], sim.u_cy[o] - sim.g_y[g]) < close_r:
				if BattleAI._mistake(sim, side, AP.M_GATE_OPEN, kn):
					break  # left open this time
				_shut(sim, side, any, g)
				break


static func _shut(sim, side: int, any: int, g: int) -> void:
	sim.queue_order({"tick": sim.tick, "type": ORDER_GATE, "unit": any, "gate": g, "on": 1,
		"player": BattleAI.AI_PLAYER_BASE + side, "seq": 8000 + g})


## A ready unit of ours (the sally's only, if `sally`) in gate g's mouth:
## its middle within 16 m of the gate's faces, or (the sally's) still in
## the town.
static func _in_mouth(sim, side: int, g: int, sally: bool) -> bool:
	var r: int = sim.wall_t / 2 + 16 * M
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_wall[u] != 0:
			continue
		if sally:
			if BattleAI._mem(sim, u, AP.MU_X) != 30:
				continue
			if (sim.veg_bits(sim.u_cx[u], sim.u_cy[u]) & MapGen.V_URBAN) != 0:
				return true
		if BattleAI._d(sim.u_cx[u] - sim.g_x[g], sim.u_cy[u] - sim.g_y[g]) < r:
			return true
	return false


## A ready unit of ours outside the town in gate g's mouth (as _in_mouth:
## back from a sally, wanting in).
static func _ours_at_gate(sim, side: int, g: int) -> bool:
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_wall[u] != 0:
			continue
		if (sim.veg_bits(sim.u_cx[u], sim.u_cy[u]) & MapGen.V_URBAN) != 0:
			continue
		if BattleAI._d(sim.u_cx[u] - sim.g_x[g], sim.u_cy[u] - sim.g_y[g]) < sim.wall_t / 2 + 16 * M:
			return true
	return false


# ------------------------------------------------------------- defenders ---

static func _classify_defender(sim, u: int) -> void:
	if sim.u_wall[u] > 0:
		if sim.fort_on != 0 and _fort_sally_unit(sim, u):
			BattleAI._set_mode(sim, u, A_FSALLY)
			sim.u_ai_y[u] = sim.u_wall[u]
			return
		BattleAI._set_mode(sim, u, A_WALLU)
		return
	if sim.fort_on != 0 and sim.in_fort(u):
		# (Slice 2c: the harbour fort's garrison on its parade holds it.)
		BattleAI._set_mode(sim, u, A_CIT)
		sim.u_ai_x[u] = sim.u_ax[u]
		sim.u_ai_y[u] = sim.u_ay[u]
		return
	for g in sim.n_gates:
		if sim.g_cit[g] == 0 and BattleAI._d(sim.u_ax[u] - sim.g_ix[g], sim.u_ay[u] - sim.g_iy[g]) \
				< AP.of(sim, sim.u_side[u])[AP.S_GATE_POST_R]:
			BattleAI._set_mode(sim, u, A_GATE)
			sim.u_ai_y[u] = g
			sim.u_ai_x[u] = 0
			return
	BattleAI._set_mode(sim, u, A_RESERVE)
	sim.u_ai_x[u] = sim.u_ax[u]
	sim.u_ai_y[u] = sim.u_ay[u]
	if _street_ai(sim, sim.u_side[u]) and _street_row(sim, u):
		_strongpoint(sim, u)


# --------------------------------------- street fighting (C7, West rows) ---
# docs/DESIGN.md "Street fighting: stances, bounds, the press in a lane".

## The street AI plays for side `side`: an open town (no gates), not Easy.
static func _street_ai(sim, side: int) -> bool:
	return sim.n_outer == 0 and sim.ai_skill[side] != AP.EASY and not sim.map_info.get("city", {}).get("mouths", []).is_empty()


## Unit u is a West row that takes stances (Rome's armies keep their
## fitted siege play).
static func _street_row(sim, u: int) -> bool:
	return sim.u_type[u] >= UT.ROME_N and sim.stance_ok(sim.u_type[u])


## The street mouths of the town, nearest the point (x, y) first (metres
## to sim units; index order on ties).
static func _mouths_from(sim, x: int, y: int) -> Array:
	var mouths: Array = sim.map_info["city"]["mouths"]
	var ix: Array = []
	for k in mouths.size():
		ix.append(k)
	ix.sort_custom(func(a, b):
		var da := BattleAI._d(int(mouths[a][0]) * M - x, int(mouths[a][1]) * M - y)
		var db := BattleAI._d(int(mouths[b][0]) * M - x, int(mouths[b][1]) * M - y)
		return da < db or (da == db and a < b))
	var out: Array = []
	for k in ix:
		out.append(Vector2i(int(mouths[k][0]) * M, int(mouths[k][1]) * M))
	return out


## A defending West unit's post in an open town (C7): skirmishers (the
## cover trait) hold a strongpoint in the street from the mouth nearest the
## attackers (shared out, nearest mouths first), line units hold the street
## behind them in the Hold street stance.
static func _strongpoint(sim, u: int) -> void:
	var side: int = sim.u_side[u]
	var cover: bool = sim.t_cover[sim.u_otype[u]] != 0
	# (Rank among its kind: the shooting skirmishers take the nearest mouths
	# first, then the cover troops who fight hand to hand; lines apart.)
	var grp := _sp_group(sim, u)
	var k := 0
	for o in sim.n_units:
		if o == u or sim.u_side[o] != side or sim.u_state[o] != U_READY or not _street_row(sim, o) or sim.in_fort(o):
			continue
		var go := _sp_group(sim, o)
		if (go < 2) == cover and (go < grp or (go == grp and o < u)):
			k += 1
	var ac := _army_centre(sim, 1 - side)
	var ms := _mouths_from(sim, ac.x, ac.y)
	var mo: Vector2i = ms[k % ms.size()]
	var pct := (SP_COVER_PCT if cover else SP_LINE_PCT) + (k / ms.size()) * SP_STEP
	if int(sim.map_info["city"].get("wwalls", 0)) >= 1:
		# (A town with works, the fort or the fort and the stake palisade,
		# balance T: defence in depth; the skirmishers cover the street
		# mouths (the palisade's gaps) from the corners as before, the line
		# troops hold the inner streets toward the plaza, where the attackers
		# come out of the lanes spent.)
		var lp := SP_PAL_LINE_PCT
		var flp: int = AP.of(sim, side)[AP.S_FORT_LINE_PCT]
		if sim.fort_on != 0 and flp > 0:
			lp = flp  # (S_FORT_LINE_PCT, docs/AI.md 72: the fort overwatches the inner streets)
		pct = mini((SP_PAL_COVER_PCT if cover else lp) + (k / ms.size()) * SP_STEP, 95)
	var px: int = sim.plaza[0]
	var py: int = sim.plaza[1]
	var zr := _df_zone_reach(sim, side)
	if zr > 0:
		# (docs/AI.md 41: out of the reach of guns at the front of the
		# attackers' deployment zone, where the street allows.)
		while pct < SP_PCT_MAX and _df_zone_d(sim, 1 - side, mo.x + (px - mo.x) * pct / 100, mo.y + (py - mo.y) * pct / 100) <= zr:
			pct = mini(pct + DF_ZONE_STEP, SP_PCT_MAX)
	var p: Vector2i = sim.open_snap(sim, mo.x + (px - mo.x) * pct / 100, mo.y + (py - mo.y) * pct / 100, sim._ground_mask(u))
	if cover:
		p = _sp_cover(sim, u, mo, Vector2i(px, py), pct, p, zr)
	sim.u_ai_x[u] = p.x
	sim.u_ai_y[u] = p.y
	var held_n := 0
	for o2 in sim.n_units:
		if o2 != u and sim.u_side[o2] == side and (sim.u_occ[o2] > 0 or sim.u_ocg[o2] > 0 \
				or (sim.u_ai[o2] == A_RESERVE and sim.occ_on != 0 and sim.occupy_near(o2, sim.u_ai_x[o2], sim.u_ai_y[o2], 512) >= 0)):
			held_n += 1
	if not cover and sim.occ_on != 0 and sim.u_cls[u] == UT.CLS_MISSILE and UT.stat(sim.u_type[u], "m_gun") != 0 \
			and held_n < SP_OCC_MAX:
		# (Slice 2c: a musket line holds the building nearest its post: its
		# men at the windows and on the roof, the door held.)
		var b: int = sim.occupy_near(u, p.x, p.y, SP_OCC_R)
		var kno := AP.of(sim, side)
		if b >= 0 and b < sim.ob_hp.size() and sim.ob_hp[b] * 100 < sim.ob_hp0[b] * kno[AP.S_RUIN_LEAVE_PCT]:
			b = -1  # (about to fall: not held; docs/AI.md 35)
		if b >= 0 and sim.ob_sn[b] >= SP_OCC_MIN and sim.occupy_refusal(sim, u, b) == "":
			sim.u_ai_x[u] = sim.ob_dx[b]
			sim.u_ai_y[u] = sim.ob_dy[b]
			BattleAI._order(sim, u, {"type": ORDER_OCCUPY, "building": b, "run": 1}, 30)
			return
	if not cover and sim.u_stance[u] == STANCE_LINE \
			and (SP_SHOT_LINE == 0 or sim.t_street[sim.u_otype[u]] != STREET_COVER_LINE):
		# (Piece 4b: shot keeps the Line stance, the cover and the latch the sim gives a line in a street; the rest
		# Hold street. The units on a wall, in the fort and in a building never come here: _classify_defender and
		# the occupy above return first.)
		BattleAI._order(sim, u, {"type": ORDER_STANCE, "stance": STANCE_HOLD}, 28)


## Balance T: a skirmisher's strongpoint is where the cover is. Points on
## the mouth-to-plaza line from SP_COVER_PCT - 10 to + 20 % (5 % steps)
## and SP_LAT_STEP to either side (SP_LAT_N steps), each scored by the 2 m
## cells within SP_COVER_R rising CS_H or more (houses, walls, goods) that
## have open ground beside them (the corners and faces a man can shoot
## round) less SP_COVER_FAR per SP_LAT_STEP away from the plain point `p0`;
## the best (first in that order on ties) on the unit's own ground (not
## within `zr` of the attackers' deployment zone, docs/AI.md 41). A West
## town's lots are scattered: the plain point stood in an open yard and the
## buccaneers held it in the open (the town of west_town lost 4 of 4).
static func _sp_cover(sim, u: int, mo: Vector2i, pl: Vector2i, pct: int, p0: Vector2i, zr: int = 0) -> Vector2i:
	var dx := pl.x - mo.x
	var dy := pl.y - mo.y
	var l := maxi(BattleAI._d(dx, dy), 1)
	var rx := -dy * SP_LAT_STEP / l
	var ry := dx * SP_LAT_STEP / l
	var gm: int = sim._ground_mask(u)
	var ra: int = sim.reach_at(p0.x, p0.y)
	var best := p0
	# (S_COVER_DIR, docs/AI.md 66: the cover facing the street mouth as well.)
	var cdir: bool = AP.of(sim, sim.u_side[u])[AP.S_COVER_DIR] != 0
	var who: int = sim.cover_who(u)
	var hw: int = BattleAI._width(sim, u) / 2
	var bs := _cover_score(sim, p0.x, p0.y)
	if cdir:
		bs += SP_COVER_DIR_W * sim.cover_rating_front(p0.x, p0.y, FM.atan2_a(mo.y - p0.y, mo.x - p0.x), hw, who)
	for q in range(-2, 5):
		var pq := clampi(pct + q * 5, 5, 95)
		var bx := mo.x + dx * pq / 100
		var by := mo.y + dy * pq / 100
		for k in range(-SP_LAT_N, SP_LAT_N + 1):
			var x := bx + rx * k
			var y := by + ry * k
			if (sim.nav_at(x, y) & gm) == 0 or sim.reach_at(x, y) != ra:
				continue
			if zr > 0 and _df_zone_d(sim, 1 - sim.u_side[u], x, y) <= zr:
				continue  # (in the reach of the attackers' deployment zone: docs/AI.md 41)
			var sc := _cover_score(sim, x, y) - SP_COVER_FAR * BattleAI._d(x - p0.x, y - p0.y) / SP_LAT_STEP
			if cdir:
				sc += SP_COVER_DIR_W * sim.cover_rating_front(x, y, FM.atan2_a(mo.y - y, mo.x - x), hw, who)
			if sc > bs:
				bs = sc
				best = Vector2i(x, y)
	return best


## Cover cells round (x, y) (_sp_cover): 2 m cells within SP_COVER_R rising
## CS_H or more with an open 4-neighbour.
static func _cover_score(sim, x: int, y: int) -> int:
	var w: int = sim.ob_w
	var h: int = sim.ob_h
	var r := SP_COVER_R >> 11
	var ci := x >> 11
	var cj := y >> 11
	var n := 0
	for j in range(maxi(cj - r, 1), mini(cj + r, h - 2) + 1):
		for i in range(maxi(ci - r, 1), mini(ci + r, w - 2) + 1):
			var c := j * w + i
			var k: int = sim.obs[c]
			if k == MapGen.C_OPEN or sim._cell_top(c, k) < sim.CS_H:
				continue
			if sim.obs[c - 1] == MapGen.C_OPEN or sim.obs[c + 1] == MapGen.C_OPEN \
					or sim.obs[c - w] == MapGen.C_OPEN or sim.obs[c + w] == MapGen.C_OPEN:
				n += 1
	return n


## Strongpoint group of unit u: 0 cover troops with missiles, 1 other cover
## troops, 2 line troops.
static func _sp_group(sim, u: int) -> int:
	if sim.t_cover[sim.u_otype[u]] == 0:
		return 2
	return 0 if sim.u_cls[u] == UT.CLS_MISSILE else 1


## An attacking West skirmisher in an open town's assault (C7): it shoots a
## defender in range from cover (an attack order: it closes to range and
## stands, its men at the corners), else goes on by bounds to its street's
## mouth (shared out) and then the plaza, ahead of the line units.
static func _bound_storm(sim, u: int) -> void:
	BattleAI._set_mode(sim, u, A_STORM)
	if _at_hand(sim, u) or _engaged(sim, u):
		return
	var side: int = sim.u_side[u]
	var cur: int = sim.u_target[u] if sim.u_order[u] == O_ATTACK else -1
	if cur >= 0 and sim.u_state[cur] == U_READY and sim.hidden_from(cur, side) and sim.tick - sim.u_hid0[cur] < UNSEEN_T:
		return  # (its target just went out of sight: it keeps at it UNSEEN_T, then looks again)
	var rng: int = sim.mrange(u) * 17 / 20
	var t := -1
	var bd := rng
	var tl := false
	var fans: bool = _fort_answer(sim, u, AP.of(sim, side))
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.hidden_from(o, side):
			continue
		if sim.u_wall[o] > 0 and (not fans or not sim.in_fort(o) or sim.is_tower(o)):
			continue
		var d := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
		if d >= rng:
			continue
		if sim.u_wall[o] > 0:
			if not sim.lof_units(u, o):
				continue
			d += FORT_ANSWER_PUSH  # (S_FORT_ANSWER: the fort's walk in reach and line, after the men in the open)
		# (A defender it has a line of fire at first, nearest first; else the
		# nearest, gone round to by the streets: fight jitter pass,
		# 2026-10-16, skirmishers stood for minutes at a house between.)
		if sim.occ_on != 0 and sim.u_occ[o] > 0:
			d += OCC_SHOOT_PUSH  # (slice 2c: men at windows are poor targets: those in the open first)
		var l: bool = sim.lof_units(u, o)
		if (l and not tl) or (l == tl and d < bd):
			bd = d
			t = o
			tl = l
	if t >= 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != t:
			BattleAI._attack(sim, u, t, 0)
		return
	var px: int = sim.plaza[0]
	var py: int = sim.plaza[1]
	var tx := px
	var ty := py
	if sim.u_ai_x[u] == 0:
		var rk := _rank(sim, u, func(o): return _street_row(sim, o) and sim.t_cover[sim.u_otype[o]] != 0)
		var mouths: Array = sim.map_info["city"]["mouths"]
		var st: Array = mouths[rk.x % mouths.size()]
		tx = int(st[0]) * M
		ty = int(st[1]) * M
		# (At its mouth, or in the town already nearer the plaza than the
		# mouth is: on to the plaza, not back out through the streets.)
		if BattleAI._d(sim.u_ax[u] - tx, sim.u_ay[u] - ty) <= 15 * M \
				or BattleAI._d(sim.u_ax[u] - px, sim.u_ay[u] - py) < BattleAI._d(tx - px, ty - py):
			sim.u_ai_x[u] = 1
			tx = px
			ty = py
	if sim.u_order[u] == O_MOVE and sim.u_bound[u] != 0 and BattleAI._d(sim.u_dx[u] - tx, sim.u_dy[u] - ty) < 6 * M:
		return
	if BattleAI._d(sim.u_ax[u] - tx, sim.u_ay[u] - ty) < 8 * M:
		return
	BattleAI._order(sim, u, {"type": 1, "x": tx, "y": ty, "facing": FM.atan2_a(py - ty, px - tx) if tx != px or ty != py \
		else sim.u_face[u], "width": BattleAI._width(sim, u), "run": 0, "ground": 1, "bound": 1}, 3)


## An attacking West line unit storming an open town (C7): a strongpoint
## within SP_WAIT_R (a defending skirmisher unit holding cover spots) still
## whole (SP_WORN % of its men, not disordered) is left to the skirmishers:
## true if u waits (halted) for it to be worn down. The wait is bounded
## (open-town pass, docs/AI.md 31): SP_WAIT_T after the first of ours began
## waiting on that strongpoint, or as soon as the unit loses SP_FIRE_PCT % of
## its men within a SP_FIRE_T mark while waiting, it goes in at the strongpoint
## at the run, and every unit of ours waiting on the same one goes with it;
## a unit that went in waits no more. (A held building is not a strongpoint
## here: its men are at the windows, not at cover spots, and the storming
## foot go at its door.)
static func _sp_wait(sim, u: int) -> bool:
	if sim.ai_prog[2] != 0:
		return false  # all out: everyone goes in
	if sim.u_ai_y[u] < 0:
		return false  # (gone in: no more waiting)
	var side: int = sim.u_side[u]
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.u_cvb[o] < 0:
			continue
		if sim.u_alive[o] * 100 < sim.u_count0[o] * SP_WORN or sim.u_disorder[o] >= 25:
			continue
		if BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u]) >= SP_WAIT_R:
			continue
		# (The wait's memory, u_ai_y: (start tick + 1) * 1024 + the strongpoint
		# while waiting, -1 - the strongpoint once gone in; u_ai_t: the men it
		# had at the last SP_FIRE_T mark * 4096 + the mark.)
		var w0 := -1
		for f in sim.n_units:
			if sim.u_side[f] != side or sim.u_state[f] != U_READY or sim.u_ai[f] != A_STORM:
				continue
			var fy: int = sim.u_ai_y[f]
			if fy == -1 - o:
				return _sp_go(sim, u, o)  # (a unit of ours went in on it: all go together)
			if fy > 0 and fy % 1024 == o and (w0 < 0 or fy / 1024 - 1 < w0):
				w0 = fy / 1024 - 1
		var mark: int = (sim.tick / SP_FIRE_T) % 4096
		var mine: int = sim.u_ai_y[u]
		if mine <= 0 or mine % 1024 != o:
			sim.u_ai_y[u] = (sim.tick + 1) * 1024 + o
			sim.u_ai_t[u] = sim.u_alive[u] * 4096 + mark
			if w0 < 0:
				w0 = sim.tick
		if sim.tick - w0 >= SP_WAIT_T:
			return _sp_go(sim, u, o)  # (waited long enough)
		if sim.u_count0[u] * SP_FIRE_PCT <= (sim.u_ai_t[u] / 4096 - sim.u_alive[u]) * 100:
			return _sp_go(sim, u, o)  # (shot up while waiting)
		if mark != sim.u_ai_t[u] % 4096:
			sim.u_ai_t[u] = sim.u_alive[u] * 4096 + mark
		if sim.u_order[u] == 1:
			BattleAI._order(sim, u, {"type": 3}, 5)
		return true
	if sim.u_ai_y[u] > 0:
		sim.u_ai_y[u] = 0  # (nothing to wait for now)
	return false


## Unit u goes in on strongpoint o now (the wait over): at it, at the run.
static func _sp_go(sim, u: int, o: int) -> bool:
	sim.u_ai_y[u] = -1 - o
	if sim.u_order[u] != O_ATTACK or sim.u_target[u] != o:
		BattleAI._attack(sim, u, o, 1)
	return true


static func _defender(sim, u: int) -> void:
	if sim.sg_on != 0 and sim.is_tower(u):
		_tower(sim, u)
		return
	var mode: int = sim.u_ai[u]
	var kn := AP.of(sim, sim.u_side[u])
	if mode == A_ESC:
		_esc_unit(sim, u)
		return
	if _leave_ruin(sim, u, kn):
		return  # (off a stretch being battered down, out of a building about to fall)
	if mode == A_PLUG:
		_plug_unit(sim, u)
		return
	if kn[AP.SK_MEM] != 0 and _sk_defender(sim, u, kn):
		return
	if mode == A_WALLU and sim.u_ai_x[u] > 0:
		# Shifting to stretch u_ai_x - 1 (_wall_shift).
		if sim.u_wall[u] == sim.u_ai_x[u]:
			sim.u_ai_x[u] = 0  # there
		elif sim.u_wall[u] == 0 and (sim.u_stair[u] != 0 or sim.u_order[u] == O_MOVE):
			return  # on its way along the streets to the other stretch
		elif sim.u_order[u] != O_MOVE and sim.u_stair[u] == 0:
			sim.u_ai_x[u] = 0  # stopped short: it stays where it is
	if mode == A_WALLU:
		if sim.u_wall[u] == 0:
			# Came down (or was ordered down): hold a post in the town.
			BattleAI._set_mode(sim, u, A_RESERVE)
			sim.u_ai_x[u] = sim.u_ax[u]
			sim.u_ai_y[u] = sim.u_ay[u]
			return
		if sim.u_fire[u] == 0 and sim.u_ammo[u] > 0:
			BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)
		if sim.n_eq > 0 and _wall_fire_tower(sim, u, kn):
			return
		_off_wall(sim, u)
		return
	if mode == A_CIT:
		_cit_guard(sim, u)
		return
	if mode == A_FSALLY:
		_fort_sally(sim, u, kn)
		return
	if mode == A_GATE:
		_gate_guard(sim, u)
		return
	if mode == A_RESERVE:
		_reserve(sim, u)
		return
	if mode == A_MOUTH:
		_mouth_unit(sim, u)
		return
	if mode == A_PLAZA:
		_plaza_unit(sim, u)
		return
	if mode == A_DCHARGE:
		_dcharge_unit(sim, u)
		return
	if mode == A_HQUAY:
		_quay_guard(sim, u)
		return
	if mode == A_HSORTIE:
		_hsortie_unit(sim, u)
		return
	if mode == A_FFALL:
		_ffall_unit(sim, u)
		return
	# Not yet classified (the army thinks first on the same tick).


## A wall missile unit with fire missiles left (AK_FIRE_WOOD) shoots at the
## nearest enemy unit in its reach pushing a siege tower (the fire kind is
## chosen by ammo_pick: its target carries a wooden piece); once none is,
## it goes back to fire at will. True while it shoots at one.
static func _wall_fire_tower(sim, u: int, kn: PackedInt32Array) -> bool:
	var best := -1
	var sk: int = sim.spec_kind(u)
	if kn[AP.AK_FIRE_WOOD] != 0 and sim.u_cls[u] == UT.CLS_MISSILE and sk >= 0 and UT.ammo_stat(sk, "fire") > 0 \
			and sim.special_left(u) > 0:
		var bd := 0
		var rng: int = sim.mrange(u)
		for o in sim.n_units:
			if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY or sim.carrying(sim, o) != EQ_TOWER:
				continue
			if not sim._in_range(u, o, rng):
				continue
			var d := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
			if best < 0 or d < bd:
				best = o
				bd = d
	if best >= 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != best:
			BattleAI._attack(sim, u, best, 0)
		sim.u_ai_y[u] = WALL_TOWER_SHOT - best  # (marked: it was told to by this)
		return true
	if sim.u_ai_y[u] <= WALL_TOWER_SHOT:
		sim.u_ai_y[u] = 0
		if sim.u_order[u] == O_ATTACK:
			BattleAI._order(sim, u, {"type": 3}, 22)  # halt: fire at will again
	return false


## A wall unit whose gate is open or broken with attackers in the town
## near it comes down (by a stair) and falls back toward the citadel (if
## its gate is still open) or the agora.
static func _off_wall(sim, u: int) -> void:
	if sim.u_stair[u] != 0 or sim.u_order[u] == O_MOVE:
		return
	var sg: int = sim.u_wall[u] - 1
	var mx: int = (sim.ws_x0[sg] + sim.ws_x1[sg]) / 2
	var my: int = (sim.ws_y0[sg] + sim.ws_y1[sg]) / 2
	var g := -1
	var gd := 0
	for k in sim.n_gates:
		if sim.g_cit[k] != 0:
			continue
		var d := BattleAI._d(sim.g_x[k] - mx, sim.g_y[k] - my)
		if g < 0 or d < gd:
			g = k
			gd = d
	if g < 0 or sim.g_state[g] == GATE_CLOSED:
		return
	var kn := AP.of(sim, sim.u_side[u])
	var t := _nearest_attacker(sim, u, sim.u_cx[u], sim.u_cy[u], kn[AP.S_OFFWALL_R], true)
	if t < 0:
		return
	if _mouth_held(sim, sim.u_side[u], g) and _inward(sim, g, sim.u_cx[t], sim.u_cy[t]) \
			< sim.wall_t / 2 + kn[AP.S_MOUTH_IN] + 8 * M:
		return  # the stack holds the gate's mouth: stay up and shoot
	var post := _fallback_post(sim, u)
	BattleAI._order(sim, u, {"type": 1, "x": post.x, "y": post.y, "facing": post.z,
		"width": BattleAI._width(sim, u), "run": 1}, 2)


## Where a defender falls back to: inside the citadel while its gate is not
## shut (spread round its middle), else the agora.
static func _fallback_post(sim, u: int) -> Vector3i:
	var k := 0
	for o in u:
		if sim.u_side[o] == sim.u_side[u]:
			k += 1
	if sim.cit_r > 0 and sim.g_state[sim.cit_gate] != GATE_CLOSED:
		var rr: int = maxi(sim.cit_r - sim.wall_t / 2 - 5 * M, 2 * M)
		var a := (k * 389) & 1023
		var r2 := rr * ((k * 7) % 10 + 2) / 12
		var x: int = sim.cit_x + FM.cos_a(a) * r2 / FM.TRIG_ONE
		var y: int = sim.cit_y + FM.sin_a(a) * r2 / FM.TRIG_ONE
		return Vector3i(x, y, FM.atan2_a(sim.g_y[sim.cit_gate] - y, sim.g_x[sim.cit_gate] - x))
	var ax: int = sim.agora[0] + ((k % 3) - 1) * sim.agora[2] / 2
	var ay: int = sim.agora[1] + ((k / 3) % 3 - 1) * sim.agora[2] / 2
	var face: int = FM.atan2_a(sim.g_y[0] - ay, sim.g_x[0] - ax) if sim.n_outer > 0 else 0
	return Vector3i(ax, ay, face)


## The citadel: when the town is lost (attackers near its gate, or more of
## them than defenders inside the walls) everyone falls back into it; its
## gate is shut once they are in or attackers come close.
static func _citadel(sim, side: int) -> void:
	var g: int = sim.cit_gate
	var kn := AP.of(sim, side)
	if sim.ai_cit[side] == 0:
		var lost := false
		var att := 0
		var dfn := 0
		for o in sim.n_units:
			if sim.u_state[o] != U_READY:
				continue
			if sim.u_side[o] == side:
				if sim.u_wall[o] == 0:
					dfn += sim.u_alive[o]
				continue
			if BattleAI._d(sim.u_cx[o] - sim.g_x[g], sim.u_cy[o] - sim.g_y[g]) < kn[AP.S_CIT_LOST_R]:
				lost = true
			if (sim.veg_bits(sim.u_cx[o], sim.u_cy[o]) & MapGen.V_URBAN) != 0:
				att += sim.u_alive[o]
		if not lost and att * 100 <= dfn * kn[AP.S_CIT_OUTNUMBER_PCT]:
			return
		sim.ai_cit[side] = 1
		# As many as the citadel holds (about 2 m2 a man), the wall units
		# first, then missile troops, then the rest by index; the others
		# fight on in the town.
		var inner: int = maxi(sim.cit_r - sim.wall_t / 2 - M, 4 * M) / M
		var room := inner * inner * 3 / 2
		var width := maxi(inner * 2 * 70 / 100, 8) * M
		for pass_n in 3:
			for u in sim.n_units:
				if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_ai[u] == A_CIT:
					continue
				var mode: int = sim.u_ai[u]
				var cls: int = sim.u_cls[u]
				if pass_n == 0 and mode != A_WALLU:
					continue
				if pass_n == 1 and cls != UT.CLS_MISSILE:
					continue
				if cls == UT.CLS_CAV or cls == UT.CLS_ART or sim.u_alive[u] > room:
					continue
				room -= sim.u_alive[u]
				BattleAI._set_mode(sim, u, A_CIT)
				var post := _fallback_post(sim, u)
				sim.u_ai_x[u] = post.x
				sim.u_ai_y[u] = post.y
				BattleAI._order(sim, u, {"type": 1, "x": post.x, "y": post.y, "facing": post.z,
					"width": mini(BattleAI._width(sim, u), width), "run": 1}, 2)
		return
	if sim.g_state[g] != GATE_OPEN:
		return
	var shut := true
	var any := -1
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY:
			continue
		any = u
		if sim.u_ai[u] == A_CIT and BattleAI._d(sim.u_cx[u] - sim.cit_x, sim.u_cy[u] - sim.cit_y) > sim.cit_r:
			shut = false
	if any < 0:
		return
	if not shut:
		for o in sim.n_units:
			if sim.u_side[o] != side and sim.u_state[o] == U_READY \
					and BattleAI._d(sim.u_cx[o] - sim.g_x[g], sim.u_cy[o] - sim.g_y[g]) < kn[AP.S_CIT_SHUT_R]:
				shut = true
				break
	if shut:
		sim.queue_order({"tick": sim.tick, "type": ORDER_GATE, "unit": any, "gate": g, "on": 1,
			"player": BattleAI.AI_PLAYER_BASE + side, "seq": 8000 + g})


## The West harbour fort's gates (slice 2c; defenders, army level): the
## main gate stays open for the garrison while no attacker is within
## FORT_SHUT_R of it and none carries a ram or ladders, then it is shut (and
## stays shut); the sally port is never opened.
static func _fort_gates(sim, side: int) -> void:
	var g: int = sim.cit_gate
	if g < 0 or sim.g_state[g] == GATE_BROKEN:
		return
	var any := -1
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY:
			any = u
			break
	if any < 0:
		return
	# The sally company (forts leftovers): the gate is opened for it going
	# out or coming back, and not shut against the ram or ladders far off
	# while it is out.
	var s := _fort_sally_of(sim, side)
	var st: int = sim.u_ai_x[s] if s >= 0 else 0
	var out: bool = s >= 0 and not sim.in_fort(s)
	var fb_out := false   # (docs/AI.md 70: a shooter falling back still outside the fort ...)
	var fb_near := false  # (... and one at the gate)
	if sim.ai_cit[side] == 2:
		for o2 in sim.n_units:
			if sim.u_side[o2] != side or sim.u_state[o2] != U_READY or sim.u_ai[o2] != A_FFALL or sim.u_wall[o2] > 0:
				continue
			if sim.u_stair[o2] == 0 and not _fort_parade(sim, o2):
				fb_out = true
				if BattleAI._d(sim.u_cx[o2] - sim.g_x[g], sim.u_cy[o2] - sim.g_y[g]) < FB_GATE_HOLD_R:
					fb_near = true
	if sim.g_state[g] == GATE_CLOSED:
		if ((s >= 0 and ((st == 1 and not out) or (st == 2 and out))) or fb_out) and not _fort_threat(sim, side) \
				and _attackers_near(sim, side, sim.g_x[g], sim.g_y[g], FORT_SHUT_R) == 0:
			sim.queue_order({"tick": sim.tick, "type": ORDER_GATE, "unit": any, "gate": g, "on": 0,
				"player": BattleAI.AI_PLAYER_BASE + side, "seq": 8000 + g})
		return
	if fb_near and _attackers_near(sim, side, sim.g_x[g], sim.g_y[g], FB_GATE_HOLD_R) == 0:
		return  # (held open for the shooters coming in)
	var away: bool = s >= 0 and (st == 1 or (st == 2 and out))
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY:
			continue
		var cq: int = sim.u_carry[o] if sim.sg_on != 0 else -1
		var d := BattleAI._d(sim.u_cx[o] - sim.g_x[g], sim.u_cy[o] - sim.g_y[g])
		if d < FORT_SHUT_R or (cq >= 0 and (sim.q_kind[cq] == EQ_RAM or _ladderish(sim.q_kind[cq])) \
				and (not away or d < FORT_BACK_R)):
			_shut(sim, side, any, g)  # (attackers near, or bringing a ram or ladders)
			return


## The fort overwatches the plaza (docs/AI.md 70, AP.S_FORT_FALLBACK; army
## level, defenders of a West fort town): once the streets fall
## (_fort_streets_lost: the plaza's capture running or half the street line
## routing or gone; ai_cit 2 from then on, hashed) every ready
## shooter of the side's (missile foot that may man walls, missiles left)
## off the walls and out of the fort, not in a melee (out of the building it
## holds too), falls back onto the fort's walls (_ffall_unit): the stretch nearest the
## plaza with room on its walk (its men in two ranks, a man a metre a rank),
## within FB_STRETCH_R of the plaza's centre (else the nearest), and AP.S_FB_GATE
## melee foot units nearest the gate (not in a melee) go in to hold it, as the
## fort's parade guard (A_CIT) FB_GATE_IN inside it; the rest fight on.
static func _fort_fallback(sim, side: int, kn: PackedInt32Array) -> void:
	if sim.ai_cit[side] == 0:
		if not _fort_streets_lost(sim, side, false, kn[AP.S_FB_LINE_PCT]):
			return
		sim.ai_cit[side] = 2
		BattleAI._count(sim, side, AP.C_SIEGE)
		# The gate's holders: the melee foot nearest the gate, once.
		var g: int = sim.cit_gate
		if g >= 0:
			for k in kn[AP.S_FB_GATE]:
				var best := -1
				var bd := 0
				for u in sim.n_units:
					if not _fb_free(sim, u, side) or (sim.u_cls[u] != UT.CLS_INF and sim.u_cls[u] != UT.CLS_PIKE):
						continue
					var d := BattleAI._d(sim.u_cx[u] - sim.g_ox[g], sim.u_cy[u] - sim.g_oy[g])
					if best < 0 or d < bd:
						best = u
						bd = d
				if best < 0:
					break
				var gx: int = sim.g_ix[g]
				var gy: int = sim.g_iy[g]
				var l := maxi(BattleAI._d(sim.cit_x - gx, sim.cit_y - gy), 1)
				var hx: int = gx + (sim.cit_x - gx) * FB_GATE_IN / l + (k * 2 - 1) * (sim.cit_y - gy) * 6 * M / l
				var hy: int = gy + (sim.cit_y - gy) * FB_GATE_IN / l - (k * 2 - 1) * (sim.cit_x - gx) * 6 * M / l
				BattleAI._set_mode(sim, best, A_CIT)
				sim.u_ai_x[best] = hx
				sim.u_ai_y[best] = hy
				_go_run(sim, best, hx, hy, FM.atan2_a(gy - hy, gx - hx), 2, 1)
	if sim.ai_cit[side] != 2:
		return
	# The shooters (every think: one that was in a melee goes when it is free).
	for u in sim.n_units:
		if not _fb_free(sim, u, side) or sim.u_cls[u] != UT.CLS_MISSILE or sim.u_ammo[u] <= 0 \
				or not sim.can_man_walls(sim, u):
			continue
		var sg := _fb_stretch(sim, u)
		if sg < 0:
			continue
		BattleAI._set_mode(sim, u, A_FFALL)
		sim.u_ai_x[u] = sg + 1
		if sim.u_fire[u] == 0:
			BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)
		_ffall_unit(sim, u)


## Unit u of side may be sent into the fort (_fort_fallback): ready, not a
## character, engine or tower, off the walls and out of the fort, in the
## streets' modes (not the gate's holders, a sally, a plug or a harbour
## role), not in a melee.
static func _fb_free(sim, u: int, side: int) -> bool:
	if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_wall[u] > 0 or sim.u_fighting[u] != 0:
		return false
	if BattleAI.is_char(sim, u) or sim.is_tower(u) or sim.t_crew[sim.u_type[u]] != 0 or sim.u_cls[u] == UT.CLS_ART \
			or sim.u_cls[u] == UT.CLS_CAV or sim.carrying(sim, u) != 0:
		return false
	var m: int = sim.u_ai[u]
	if m != A_RESERVE and m != A_PLAZA and m != A_MOUTH and m != A_GATE and m != A_DCHARGE:
		return false
	return not sim.in_fort(u)


## A stretch of the fort's walls for falling-back shooter u: of those whose
## walk's middle is within FB_STRETCH_R of the plaza's centre, nearest it
## first, the first with room for u (its men / 2 m of walk beside the wall
## units and the fallers already there), else the one of those with the most
## room; none so near: the stretch nearest the plaza. -1 none standing.
static func _fb_stretch(sim, u: int) -> int:
	var px: int = sim.plaza[0]
	var py: int = sim.plaza[1]
	var n: int = sim.ws_x0.size()
	var used := PackedInt32Array()
	used.resize(n)
	used.fill(0)
	for o in sim.n_units:
		if sim.u_side[o] != sim.u_side[u] or sim.u_state[o] != U_READY:
			continue
		var so := -1
		if sim.u_wall[o] > 0:
			so = sim.u_wall[o] - 1
		elif sim.u_ai[o] == A_FFALL:
			so = sim.u_ai_x[o] - 1
		if so >= 0 and so < n:
			used[so] += (sim.u_alive[o] + 1) / 2 * M
	var need: int = (sim.u_alive[u] + 1) / 2 * M
	var best := -1
	var bd := 0
	var room_best := -1
	var room_v := -(1 << 30)
	var near_best := -1
	var near_d := 0
	for sg in n:
		if sg < sim.ws_state.size() and sim.ws_state[sg] != WS_STANDING:
			continue
		var l: int = sim.seg_len(sim, sg)
		var mp: Vector2i = sim.seg_pt(sim, sg, l / 2)
		var d := BattleAI._d(mp.x - px, mp.y - py)
		if near_best < 0 or d < near_d:
			near_best = sg
			near_d = d
		if d > FB_STRETCH_R:
			continue
		var room := l - used[sg]
		if room >= need and (best < 0 or d < bd):
			best = sg
			bd = d
		if room > room_v:
			room_v = room
			room_best = sg
	if best >= 0:
		return best
	return room_best if room_best >= 0 else near_best


## A shooter falling back into the fort (A_FFALL, docs/AI.md 70): on its
## stretch's walk it is a wall unit (A_WALLU: it stands and shoots at will);
## on its way it goes at the run to the walk's middle; shut out (the gate
## shut, attackers by it) it fights on in the town where it stands.
static func _ffall_unit(sim, u: int) -> void:
	if sim.u_wall[u] > 0:
		BattleAI._set_mode(sim, u, A_WALLU)
		if sim.u_fire[u] == 0 and sim.u_ammo[u] > 0:
			BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)
		return
	if sim.u_stair[u] != 0 or sim.u_fighting[u] != 0:
		return
	var g: int = sim.cit_gate
	if g >= 0 and sim.g_state[g] == GATE_CLOSED and not _fort_parade(sim, u) \
			and _attackers_near(sim, sim.u_side[u], sim.g_x[g], sim.g_y[g], FORT_SHUT_R) > 0:
		BattleAI._set_mode(sim, u, A_RESERVE)  # (shut out: it fights on where it is)
		sim.u_ai_x[u] = sim.u_ax[u]
		sim.u_ai_y[u] = sim.u_ay[u]
		return
	var sg: int = sim.u_ai_x[u] - 1
	if sg < 0 or sg >= sim.ws_x0.size():
		return
	var p: Vector2i = sim.seg_pt(sim, sg, sim.seg_len(sim, sg) / 2)
	_go_run(sim, u, p.x, p.y, sim.ws_dir[sg], 4, 1)


## Unit u's middle stands on the fort's parade (its own cells, not where
## it is going: in_fort reads the anchor).
static func _fort_parade(sim, u: int) -> bool:
	if sim.fort_cmp < 0:
		return false
	var i: int = sim.u_cx[u] >> 11
	var j: int = sim.u_cy[u] >> 11
	if i < 0 or j < 0 or i >= sim.ob_w or j >= sim.ob_h:
		return false
	return sim.cmp[j * sim.ob_w + i] == sim.fort_cmp


## The fort's sally company (forts leftovers, docs/AI.md 29): the biggest
## unit (lowest index on ties) on the fort's walls that is not a fixed gun,
## when another (its guard) stands on them too.
static func _fort_sally_unit(sim, u: int) -> bool:
	if sim.u_wall[u] == 0 or sim.t_fixed[sim.u_type[u]] != 0 or not sim.can_man_walls(sim, u):
		return false
	var other := false
	for o in sim.n_units:
		if o == u or sim.u_side[o] != sim.u_side[u] or sim.u_wall[o] == 0 or sim.t_fixed[sim.u_type[o]] != 0 \
				or sim.u_state[o] != U_READY:
			continue
		if sim.u_alive[o] > sim.u_alive[u] or (sim.u_alive[o] == sim.u_alive[u] and o < u):
			return false
		other = true
	return other


## Side's ready sally company (A_FSALLY), -1 none.
static func _fort_sally_of(sim, side: int) -> int:
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_ai[u] == A_FSALLY:
			return u
	return -1


## The sally is due: the attackers hold the plaza (the capture running) or
## its approach (a ready unit of CAPTURE_MEN or more within the plaza's
## capture box widened by CAPTURE_CLEAR + FORT_SALLY_APP), or the street
## line is broken (half or more of the defenders' West line units holding
## the streets routing or gone).
static func _fort_sally_due(sim, side: int) -> bool:
	return _fort_streets_lost(sim, side, true)


## The town's streets are lost (docs/AI.md 70, the fallback's trigger): the
## attackers hold the plaza (its capture running) or half or more of the
## defenders' West line units holding the streets are routing or gone; with
## `approach` (the sally's rule) also an attacking unit of CAPTURE_MEN or
## more within the plaza's capture box widened by CAPTURE_CLEAR +
## FORT_SALLY_APP.
static func _fort_streets_lost(sim, side: int, approach: bool = false, line_pct: int = 50) -> bool:
	if sim.cap_t > 0:
		return true
	var px: int = sim.plaza[0]
	var py: int = sim.plaza[1]
	var r: int = sim.plaza[3] + sim.CAPTURE_CLEAR + FORT_SALLY_APP
	var n_line := 0
	var n_gone := 0
	for o in sim.n_units:
		if sim.u_side[o] != side:
			if approach and sim.u_state[o] == U_READY and sim.u_alive[o] >= sim.CAPTURE_MEN and sim.u_wall[o] == 0 \
					and not BattleAI.is_char(sim, o) and absi(sim.u_cx[o] - px) <= r and absi(sim.u_cy[o] - py) <= r:
				return true
			continue
		var m: int = sim.u_ai[o]
		if m == A_FSALLY or m == A_WALLU or m == A_CIT or m == A_FFALL or not _street_row(sim, o) or sim.t_cover[sim.u_otype[o]] != 0 \
				or sim.u_cls[o] == UT.CLS_ART:
			continue
		n_line += 1
		if sim.u_state[o] != U_READY:
			n_gone += 1
	return n_line > 0 and n_gone * 100 >= n_line * line_pct


## Attackers bring a ram or ladders within FORT_BACK_R of the fort's gate.
static func _fort_threat(sim, side: int) -> bool:
	if sim.sg_on == 0:
		return false
	var g: int = sim.cit_gate
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY:
			continue
		var cq: int = sim.u_carry[o]
		if cq >= 0 and (sim.q_kind[cq] == EQ_RAM or _ladderish(sim.q_kind[cq])) \
				and BattleAI._d(sim.u_cx[o] - sim.g_x[g], sim.u_cy[o] - sim.g_y[g]) < FORT_BACK_R:
			return true
	return false


## The sally's post: the street post nearest the fort's gate (outside) of a
## ready defending unit holding the streets (not one in the fort); none: the
## plaza.
static func _fort_sally_post(sim, u: int) -> Vector2i:
	var g: int = sim.cit_gate
	var best := Vector2i(sim.plaza[0], sim.plaza[1])
	var bd := -1
	for o in sim.n_units:
		if o == u or sim.u_side[o] != sim.u_side[u] or sim.u_state[o] != U_READY or sim.u_ai[o] != A_RESERVE \
				or not _street_row(sim, o) or sim.in_fort(o):
			continue
		var d := BattleAI._d(sim.u_ai_x[o] - sim.g_ox[g], sim.u_ai_y[o] - sim.g_oy[g])
		if bd < 0 or d < bd:
			bd = d
			best = Vector2i(sim.u_ai_x[o], sim.u_ai_y[o])
	return best


## The fort's sally company (forts leftovers; docs/DESIGN.md "Forts and
## fighting from buildings"): on the parapets it shoots like any wall unit;
## once the sally is due (_fort_sally_due) it goes down and out by the main
## gate in Line stance to the street post nearest it (_fort_sally_post) and
## holds it as a reserve, shooting; when attackers bring a ram or ladders
## within FORT_BACK_R of the gate it goes back up onto its stretch, for good.
static func _fort_sally(sim, u: int, kn: PackedInt32Array) -> void:
	var side: int = sim.u_side[u]
	var st: int = sim.u_ai_x[u]
	var sg: int = sim.u_ai_y[u] - 1
	var shoot: bool = sim.u_cls[u] == UT.CLS_MISSILE and sim.u_ammo[u] > 0
	if shoot and sim.u_fire[u] == 0:
		BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)
	if sim.u_stair[u] != 0:
		return  # on a stair
	if st == 0 or st == 3:
		if sim.u_wall[u] > 0:
			if st == 0 and _fort_sally_due(sim, side) and not _fort_threat(sim, side):
				sim.u_ai_x[u] = 1
				BattleAI._count(sim, side, AP.C_SIEGE)
				if sim.stance_ok(sim.u_type[u]) and sim.u_stance[u] != STANCE_LINE:
					BattleAI._order(sim, u, {"type": ORDER_STANCE, "stance": STANCE_LINE}, 28)
				_fort_sally_go(sim, u)
			return
		st = 2
		sim.u_ai_x[u] = 2  # (off its stretch: back up)
	if st == 1:
		if _fort_threat(sim, side):
			sim.u_ai_x[u] = 2
			st = 2
		else:
			if _engaged(sim, u):
				return
			if not shoot:
				var t := _nearest_attacker(sim, u, sim.u_cx[u], sim.u_cy[u], kn[AP.S_RESERVE_R], true)
				if t >= 0:
					BattleAI._attack(sim, u, t, 0)
					return
			_fort_sally_go(sim, u)
			return
	# Going back up (st 2).
	if sim.u_wall[u] > 0:
		sim.u_ai_x[u] = 3
		return
	if sg < 0 or _engaged(sim, u):
		return
	var p: Vector2i = sim.seg_pt(sim, sg, sim.seg_len(sim, sg) / 2)
	_go_run(sim, u, p.x, p.y, sim.ws_dir[sg], 4, 1)


## The sally company to its post (at the run while far from it).
static func _fort_sally_go(sim, u: int) -> void:
	var p := _fort_sally_post(sim, u)
	var face: int = FM.atan2_a(p.y - sim.g_oy[sim.cit_gate], p.x - sim.g_ox[sim.cit_gate])
	var far: bool = BattleAI._d(sim.u_ax[u] - p.x, sim.u_ay[u] - p.y) > SP_RUN_R
	_go_run(sim, u, p.x, p.y, face, 10, 1 if far else 0)


## Storming the West harbour fort (slice 2c): unit u is one of the party
## that takes its parade: in the fort or on its walls already, or foot of
## the two units nearest its gate once the gate is open or broken.
static func _fort_party(sim, u: int) -> bool:
	if sim.in_fort(u):
		return true
	var g: int = sim.cit_gate
	if g < 0 or sim.g_state[g] == GATE_CLOSED or (sim.u_cls[u] != UT.CLS_INF and sim.u_cls[u] != UT.CLS_PIKE):
		return false
	var d := BattleAI._d(sim.u_cx[u] - sim.g_ox[g], sim.u_cy[u] - sim.g_oy[g])
	var nearer := 0
	for o in sim.n_units:
		if o == u or sim.u_side[o] != sim.u_side[u] or sim.u_state[o] != U_READY \
				or (sim.u_cls[o] != UT.CLS_INF and sim.u_cls[o] != UT.CLS_PIKE):
			continue
		var d2 := BattleAI._d(sim.u_cx[o] - sim.g_ox[g], sim.u_cy[o] - sim.g_oy[g])
		if d2 < d or (d2 == d and o < u):
			nearer += 1
	return nearer < 2


## The attackers' choice at a West harbour fort (slice 2c; once, at their
## first think): storm the fort as well as the town (ai_fort 2) when they
## have a way in of their own and the fort holds FORT_STORM_PCT % of the
## defenders' strength or more, or they are as strong as all the defenders by
## the edge their kit needs (_fort_need); else take the town round it (1). The
## town taken wins the battle either way (a storm under AP.S_FORT_PRESS goes on
## past it: fort_press).
static func _fort_choice(sim, side: int) -> void:
	var need := _fort_need(sim, side)
	var own := _fort_own(sim, side)
	var dfn := 0
	var fort := 0
	for u in sim.n_units:
		if sim.u_side[u] == side or sim.u_state[u] != U_READY or sim.is_tower(u) or BattleAI.is_char(sim, u):
			continue
		var st: int = sim.u_alive[u] * UT.stat(sim.u_type[u], "cost")
		dfn += st
		if sim.in_fort(u):
			fort += st
	var storm := need > 0 and (fort * 100 >= dfn * FORT_STORM_PCT or own * 100 >= dfn * need)
	sim.ai_fort[side] = 2 if storm else 1


## Poles and a ram storm the fort (docs/AI.md 60, 2026-11-05): the strength edge
## (% of the defenders' men x cost) at which side storms the fort, by the best
## way in it has: guns of its own (not a tower's) AP.S_FORT_GUN_PCT, a ram
## (or, with AP.S_FORT_BATTER, a gate batterer, or fire missiles against a
## walls-1 fort's timber gate) AP.S_FORT_RAM_PCT, ladders or scaling poles alone
## AP.S_FORT_POLES_PCT; 0 none (no way in: the town only). Easy 250 for every
## kit, no batterer: the rule as built in slice 2c.
static func _fort_need(sim, side: int) -> int:
	var kn := AP.of(sim, side)
	var climb := false
	var ram := false
	var guns := false
	for q in sim.n_eq:
		if sim.q_side[q] == side and sim.q_state[q] != Q_WRECKED:
			if sim.q_kind[q] == EQ_RAM:
				ram = true
			elif _ladderish(sim.q_kind[q]):
				climb = true
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or BattleAI.is_char(sim, u):
			continue
		var ty: int = sim.u_type[u]
		if sim.u_cls[u] == UT.CLS_ART and UT.stat(ty, "m_gun") != 0 and not sim.is_tower(u):
			guns = true  # (guns of its own: the gate can be battered)
		elif kn[AP.S_FORT_BATTER] != 0:
			if sim.t_mbat[ty] > 0:
				ram = true
			elif sim.city_walls == 1 and _fire_shooter(sim, u):
				ram = true
	var need := 0
	if guns:
		need = kn[AP.S_FORT_GUN_PCT]
	if ram and (need == 0 or kn[AP.S_FORT_RAM_PCT] < need):
		need = kn[AP.S_FORT_RAM_PCT]
	if climb and (need == 0 or kn[AP.S_FORT_POLES_PCT] < need):
		need = kn[AP.S_FORT_POLES_PCT]
	return need


## Unit u shoots fire (its standard kind or the special kind it carries), with missiles left.
static func _fire_shooter(sim, u: int) -> bool:
	if sim.u_ammo[u] <= 0:
		return false
	var k: int = sim.t_m_ak[sim.u_type[u]]
	if k >= 0 and sim.t_k_fire[k] > 0:
		return true
	var sk: int = sim.spec_kind(u)
	return sk >= 0 and sim.t_k_fire[sk] > 0


## Side's strength for the fort choice: its ready men x the rows' "cost", characters left out.
static func _fort_own(sim, side: int) -> int:
	var own := 0
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and not BattleAI.is_char(sim, u):
			own += sim.u_alive[u] * UT.stat(sim.u_type[u], "cost")
	return own


## The town round the fort has just fallen to side (BattleSim._update_capture;
## docs/AI.md 60): true when its AI storms the fort on (the battle then goes on
## till the fort falls, the storm gives up or time runs out), false when the
## town taken ends the battle with the fort holding (as built in slice 2c; a
## human side, and Easy: AP.S_FORT_PRESS 0). A side that chose the town only
## (ai_fort 1) weighs the storm again against the fort's garrison alone, at its
## kit's edge (_fort_need; the FORT_STORM_PCT share no longer means anything).
static func fort_press(sim, side: int) -> bool:
	if sim.ai_sides[side] == 0:
		return false
	if AP.of(sim, side)[AP.S_FORT_PRESS] == 0:
		return false
	if sim.ai_fort[side] == 2:
		return true
	if sim.ai_fort[side] != 1:
		return false
	var need := _fort_need(sim, side)
	if need <= 0:
		return false
	var fort := 0
	for u in sim.n_units:
		if sim.u_side[u] != side and sim.u_state[u] == U_READY and not sim.is_tower(u) and not BattleAI.is_char(sim, u) \
				and sim.in_fort(u):
			fort += sim.u_alive[u] * UT.stat(sim.u_type[u], "cost")
	if fort <= 0 or _fort_own(sim, side) * 100 < fort * need:
		return false
	sim.ai_fort[side] = 2
	return true


## A unit posted in the citadel (A_CIT) whose row would fall back from a charge by the town rule in the Line stance
## (BattleSim.town_fallback_row: loose shot in a town) is given the Hold stance, once: the sim's fall-back took it out
## through the open citadel gate and kept the gate from shutting (docs/AI.md 98). Skirmisher rows are not changed.
static func _cit_hold(sim, u: int) -> void:
	if sim.u_stance[u] != STANCE_HOLD and sim.town_fallback_row(u) and sim.stance_ok(sim.u_type[u]):
		BattleAI._order(sim, u, {"type": ORDER_STANCE, "stance": STANCE_HOLD}, 28)


## In the citadel: attack attackers that get in, else hold the post
## (missile troops shoot from it).
static func _cit_guard(sim, u: int) -> void:
	if sim.u_wall[u] > 0 or sim.u_stair[u] != 0:
		return
	if _engaged(sim, u):
		return
	var t := -1
	var best_d: int = sim.cit_r + AP.of(sim, sim.u_side[u])[AP.S_CIT_REACT]
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY:
			continue
		var d := BattleAI._d(sim.u_cx[o] - sim.cit_x, sim.u_cy[o] - sim.cit_y)
		if d < best_d:
			best_d = d
			t = o
	if t >= 0 and sim.u_cls[u] != UT.CLS_ART and not (sim.u_cls[u] == UT.CLS_MISSILE and sim.u_ammo[u] > 0):
		BattleAI._attack(sim, u, t, 0)
		return
	if sim.u_cls[u] == UT.CLS_MISSILE and sim.u_fire[u] == 0 and sim.u_ammo[u] > 0:
		BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)
	_go_home(sim, u, sim.u_ai_x[u], sim.u_ai_y[u], sim.u_dface[u], 6)


## Gate guard: fight attackers at (or through) the gate, else hold the post.
static func _gate_guard(sim, u: int) -> void:
	var g: int = sim.u_ai_y[u]
	var gx: int = sim.g_ix[g]
	var gy: int = sim.g_iy[g]
	if _engaged(sim, u):
		return
	var kn := AP.of(sim, sim.u_side[u])
	var t := _nearest_attacker(sim, u, gx, gy, kn[AP.S_GATE_REACT], false)
	if t >= 0:
		BattleAI._attack(sim, u, t, 0)
		return
	if sim.g_state[g] == GATE_BROKEN:
		# The gate has fallen and nobody is at it: hold the street behind.
		var t2 := _nearest_attacker(sim, u, gx, gy, kn[AP.S_STREET_R], true)
		if t2 >= 0:
			BattleAI._attack(sim, u, t2, 0)
			return
	var dir: int = sim.g_dir[g]
	var hx: int = gx - FM.cos_a(dir) * 5 * M / FM.TRIG_ONE
	var hy: int = gy - FM.sin_a(dir) * 5 * M / FM.TRIG_ONE
	_go_home(sim, u, hx, hy, dir, 8)


## Reserve: attack attackers inside the settlement near the post, else hold.
static func _reserve(sim, u: int) -> void:
	if sim.occ_on != 0 and (sim.u_occ[u] > 0 or sim.u_ocg[u] > 0):
		# (Holding a building, or on its way in: it shoots from its windows.)
		if sim.u_fire[u] == 0 and sim.u_ammo[u] > 0:
			BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)
		return
	if _engaged(sim, u):
		return
	var kn := AP.of(sim, sim.u_side[u])
	if kn[AP.S_DEF_FIRE] != 0 and _df_fire(sim, u, kn):
		return  # (under fire from shooters in the field: docs/AI.md 41)
	var hx: int = sim.u_ai_x[u]
	var hy: int = sim.u_ai_y[u]
	var t := _nearest_attacker(sim, u, hx, hy, kn[AP.S_RESERVE_R], true)
	if t >= 0 and sim.u_cls[u] != UT.CLS_ART:
		if sim.u_cls[u] == UT.CLS_MISSILE and sim.u_ammo[u] > 0:
			if kn[AP.S_LOF_STEP] > 0 and not _lof_step(sim, u, kn, hx, hy) and kn[AP.S_LOF_HOME] != 0:
				_go_home(sim, u, hx, hy, sim.u_dface[u], 6)  # (stepped off and nobody left in its reach: back; docs/AI.md 67)
			return  # shoot from the post (fire at will)
		if (sim.u_order[u] != O_ATTACK or sim.u_target[u] != t) \
				and BattleAI._mistake(sim, sim.u_side[u], AP.M_LATE_FLANK, kn):
			return  # attackers in the streets, noticed late
		var run_r := kn[AP.S_RESERVE_RUN]
		BattleAI._attack(sim, u, t, 1 if BattleAI._dist2(sim, u, t) < run_r * run_r else 0)
		return
	if kn[AP.S_LOF_STEP] > 0 and sim.u_cls[u] == UT.CLS_MISSILE and sim.u_ammo[u] > 0 and _lof_step(sim, u, kn, hx, hy):
		return  # (attackers in reach outside the town: from its post, or a short step from it for a line; docs/AI.md 66)
	var face: int = FM.atan2_a(sim.g_y[0] - hy, sim.g_x[0] - hx) if sim.n_outer > 0 else sim.u_dface[u]
	if sim.n_outer == 0 and _street_row(sim, u) and BattleAI._d(sim.u_ax[u] - hx, sim.u_ay[u] - hy) > SP_RUN_R:
		# (A West unit far from its street post: there at the run, before the
		# attackers reach the mouth; it walked 120 m and was caught on the way
		# by the first volley: balance T.)
		_go_run(sim, u, hx, hy, face, 10, 1)
		return
	_go_home(sim, u, hx, hy, face, 10)


## S_LOF_STEP (docs/AI.md 66): defending flat-weapon missile unit u at its
## post (hx, hy) with attackers it sees in its reach: with a line of fire at
## one of them it shoots from where it stands; with none it steps to the best
## fire spot within S_LOF_STEP of the post (BattleSim.fire_spot, scored: the
## line across its front, the cover facing the enemy, the walk), facing the
## nearest; looked for at most every S_LOF_STEP_EVERY ticks. True while it
## holds there (on its way, or attackers in reach and it within S_LOF_STEP +
## 4 m of its post): no going home meanwhile; once they are gone, home.
static func _lof_step(sim, u: int, kn: PackedInt32Array, hx: int, hy: int) -> bool:
	if sim.obs_on == 0 or UT.stat(sim.u_type[u], "m_arc") != 0 or sim.u_wall[u] != 0 \
			or (sim.occ_on != 0 and (sim.u_occ[u] > 0 or sim.u_ocg[u] > 0)):
		return false
	var step: int = kn[AP.S_LOF_STEP]
	if kn[AP.S_LOF_LEASH] > 0:
		step = kn[AP.S_LOF_LEASH]  # (docs/AI.md 67: 20 m for a step that gains a line)
	var off := BattleAI._d(sim.u_ax[u] - hx, sim.u_ay[u] - hy)
	if off > step + 4 * M and sim.u_order[u] != O_MOVE:
		return false
	var side: int = sim.u_side[u]
	# (The lines are read only on its look ticks, every S_LOF_STEP_EVERY; between
	# them it holds while an attacker is in reach.)
	var look: bool = sim.u_order[u] != O_MOVE and (sim.tick + u * 7) % S_LOF_STEP_EVERY < kn[AP.UNIT_THINK]
	var near := -1
	var nd := 0
	var lined := false
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.hidden_from(o, side) or sim.u_wall[o] > 0:
			continue
		if sim.shp_on != 0 and sim.is_ship(o):
			continue
		var d := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
		if d > sim.range_vs(u, o):
			continue
		if near < 0 or d < nd:
			near = o
			nd = d
		if not look:
			break  # (one in reach is enough between looks)
		if sim.lof_units(u, o):
			lined = true
			break  # (it has a line at one: it shoots from here)
	if near < 0:
		return false
	if lined or not look:
		return true
	var sp: Vector3i = sim.fire_spot(u, near, step)
	if sp.z == 0 or BattleAI._d(sp.x - sim.u_ax[u], sp.y - sim.u_ay[u]) < 2 * M \
			or BattleAI._d(sp.x - hx, sp.y - hy) > step + 2 * M:
		if kn[AP.S_LOF_HOME] != 0 and off > 4 * M and (sp.z == 0 or BattleAI._d(sp.x - sim.u_ax[u], sp.y - sim.u_ay[u]) >= 2 * M):
			# (Stepped off its post, no line here and none within the leash: back to the post; docs/AI.md 67.)
			BattleAI._count(sim, side, AP.C_SIEGE)
			sim.stat_step_home += 1
			BattleAI._move(sim, u, hx, hy, sim.u_dface[u], BattleAI._width(sim, u), 0, 3)
		return true
	BattleAI._count(sim, side, AP.C_SIEGE)
	sim.stat_step_go += 1
	BattleAI._move(sim, u, sp.x, sp.y, FM.atan2_a(sim.u_cy[near] - sp.y, sim.u_cx[near] - sp.x), BattleAI._width(sim, u), 0, 3)
	return true


# ------------------------------------------------ defenders: the layout ---
# docs/AI.md 16 (part 2c). Once the attacked gate is read from the field
# (the defending side's ai_gate), the foot reserve stacks up in its inner
# mouth (A_MOUTH, u_ai_x the gate, u_ai_y the place in the stack: 0 the
# front across the gateway's inner end, facing out, the rest one behind the
# other inward), the riders and one foot unit hold the plaza (A_PLAZA), the
# guards of the quiet gates join the stack (a rider, or a small guard, left
# as each one's token), a second attack at another gate gets a unit back,
# and the front is relieved by the next unit when it tires.

## The layout, army level (every ARMY_THINK).
static func _layout(sim, side: int, kn: PackedInt32Array) -> void:
	var prev: int = sim.ai_gate[side]
	# Which gates are under attack (_threat), once per think.
	var rr: int = maxi(kn[AP.S_GUARD_JOIN], 120 * M)
	var thr := _threats(sim, side, rr)
	var ag := _read_gate(sim, side, kn, thr)
	if ag < 0:
		return
	if prev < 0:
		_layout_start(sim, side, ag)
	elif prev != ag:
		# The attack moved to another gate: the stack follows it.
		for u in sim.n_units:
			if sim.u_side[u] == side and sim.u_ai[u] == A_MOUTH:
				sim.u_ai_x[u] = ag
	if kn[AP.S_GUARD_JOIN] > 0:
		_pull_guards(sim, side, ag, kn, thr if kn[AP.S_GUARD_JOIN] == rr else _threats(sim, side, kn[AP.S_GUARD_JOIN]))
	if kn[AP.S_WALL_SHIFT] != 0:
		_wall_shift(sim, side, ag)
	_absorb(sim, side, ag)
	_compact(sim, side)
	if kn[AP.S_ROT_PCT] > 0:
		_relieve(sim, side, kn)


## The attacked gate (the defending side's ai_gate, -1 none yet): a gate
## hit in the last 5 s, or open or broken with attackers within 100 m of
## it, at once; else (S_READ_R > 0) the gate the attackers' army points at
## (_field_gate) once it has for S_READ_TICKS. A gate still under attack
## stays the attacked one (a second attack elsewhere: _pull_guards).
static func _read_gate(sim, side: int, kn: PackedInt32Array, thr: PackedByteArray) -> int:
	var ag: int = sim.ai_gate[side]
	var sure := -1
	for g in sim.n_gates:
		if sim.g_cit[g] != 0 or g == ag:
			continue
		if (sim.g_state[g] == GATE_CLOSED and sim.tick - sim.g_hit_t[g] < 50) or (sim.g_state[g] != GATE_CLOSED \
				and _attackers_near(sim, side, sim.g_x[g], sim.g_y[g], 100 * M) > 0):
			sure = g
			break
	var cand := sure
	if cand < 0 and kn[AP.S_READ_R] > 0:
		cand = _field_gate(sim, side, kn)
	var k := side * 2
	if cand < 0 or cand == ag:
		sim.ai_lay[k] = -1
		return ag
	if ag >= 0 and thr[ag] != 0:
		sim.ai_lay[k] = -1
		return ag
	if sim.ai_lay[k] != cand:
		sim.ai_lay[k] = cand
		sim.ai_lay[k + 1] = sim.tick
	if sure < 0 and sim.tick - sim.ai_lay[k + 1] < kn[AP.S_READ_TICKS]:
		return ag
	sim.ai_gate[side] = cand
	sim.ai_lay[k] = -1
	BattleAI._count(sim, side, AP.C_SIEGE)
	return cand


## The outer gate the attackers' army points at, -1 none: each ready
## attacking unit's strength counts for the outer gate nearest it with its
## outside within S_READ_R (a battery or foot ordered at a gate: for that
## gate, twice; a unit carrying the ram or ladders: the gate nearest where
## it goes, twice), each planted ladder set a quarter of the army for the
## gate nearest it; the best gate once it has S_READ_PCT % of the army.
static func _field_gate(sim, side: int, kn: PackedInt32Array) -> int:
	var sc := PackedInt32Array()
	sc.resize(sim.n_gates)
	sc.fill(0)
	var r: int = kn[AP.S_READ_R]
	var total := 0
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or BattleAI.is_char(sim, o):
			continue
		var w: int = sim.u_alive[o] * UT.stat(sim.u_type[o], "cost")
		total += w
		var g: int = sim.u_gtarget[o]
		if g >= 0 and sim.g_cit[g] == 0:
			w *= 2
		elif sim.n_eq > 0 and sim.u_carry[o] >= 0 and sim.u_order[o] == O_MOVE:
			g = _outer_gate_near(sim, sim.u_dx[o], sim.u_dy[o], r)
			w *= 2
		else:
			g = _outer_gate_near(sim, sim.u_cx[o], sim.u_cy[o], r)
		if g >= 0:
			sc[g] += w
	for q in sim.n_eq:
		if sim.q_side[q] != side and sim.q_state[q] == Q_PLANTED:
			var g2 := _outer_gate_near(sim, sim.q_x[q], sim.q_y[q], r)
			if g2 >= 0:
				sc[g2] += total / 4
	var best := -1
	for g in sim.n_gates:
		if sc[g] > 0 and (best < 0 or sc[g] > sc[best]):
			best = g
	if best < 0 or sc[best] * 100 < total * kn[AP.S_READ_PCT]:
		return -1
	return best


## The outer gate whose outside point is nearest (x, y) and within r; -1.
static func _outer_gate_near(sim, x: int, y: int, r: int) -> int:
	var best := -1
	var bd := r
	for g in sim.n_gates:
		if sim.g_cit[g] != 0:
			continue
		var d := BattleAI._d(sim.g_ox[g] - x, sim.g_oy[g] - y)
		if d < bd:
			best = g
			bd = d
	return best


## Per outer gate, under attack (1): hit in the last 30 s, open or broken
## with attackers within 100 m, or attacking foot within r of its outside
## and nearer it than any other outer gate.
static func _threats(sim, side: int, r: int) -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(sim.n_gates)
	t.fill(0)
	for g in sim.n_gates:
		if sim.g_cit[g] != 0:
			continue
		if sim.tick - sim.g_hit_t[g] < 300 or (sim.g_state[g] != GATE_CLOSED \
				and _attackers_near(sim, side, sim.g_x[g], sim.g_y[g], 100 * M) > 0):
			t[g] = 1
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY:
			continue
		var c: int = sim.u_cls[o]
		if c == UT.CLS_INF or c == UT.CLS_PIKE:
			var g2 := _outer_gate_near(sim, sim.u_cx[o], sim.u_cy[o], r)
			if g2 >= 0:
				t[g2] = 1
	return t


## The attack is read (gate ag): the reserve's foot and the gate's guard
## form the stack, nearest the gate first (spears 10 m, light foot 40 m
## further back in the reckoning: pikes and heavy foot to the front); the
## riders go to the plaza, and with none the stack's last unit of three or
## more (_compact).
static func _layout_start(sim, side: int, ag: int) -> void:
	var front := _mouth_front(sim, ag, AP.of(sim, side), 0)
	var us := PackedInt32Array()
	var ks := PackedInt32Array()
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_wall[u] != 0 or sim.u_stair[u] != 0:
			continue
		var m: int = sim.u_ai[u]
		if m != A_RESERVE and not (m == A_GATE and sim.u_ai_y[u] == ag):
			continue
		var c: int = sim.u_cls[u]
		if c == UT.CLS_CAV:
			BattleAI._set_mode(sim, u, A_PLAZA)
			continue
		if c != UT.CLS_INF and c != UT.CLS_PIKE:
			continue
		var ty: int = sim.u_type[u]
		var key: int = BattleAI._d(sim.u_ax[u] - front.x, sim.u_ay[u] - front.y) / M + maxi(100 - sim.u_alive[u], 0)
		if ty == UT.SPEAR:
			key += 10
		elif ty == UT.LIGHT:
			key += 40
		elif ty != UT.HEAVY and ty != UT.PIKE:
			key += 20
		# (Insertion by key, then index: a fixed order.)
		var at := us.size()
		while at > 0 and ks[at - 1] > key:
			at -= 1
		us.insert(at, u)
		ks.insert(at, key)
	for i in us.size():
		BattleAI._set_mode(sim, us[i], A_MOUTH)
		sim.u_ai_x[us[i]] = ag
		sim.u_ai_y[us[i]] = i
	BattleAI._count(sim, side, AP.C_SIEGE)


## The guards of quiet gates (no threat within S_GUARD_JOIN) join the
## stack's tail; each such gate keeps a token (A_GATE, u_ai_x 1): a rider
## of ours not fighting, else its guard if it has at most S_TOKEN_MEN men.
## A threatened gate other than ag with no guard but a token gets the
## stack's tail unit back (third place or later, not fighting).
static func _pull_guards(sim, side: int, ag: int, kn: PackedInt32Array, thr: PackedByteArray) -> void:
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_ai[u] != A_GATE or sim.u_ai_x[u] != 0:
			continue
		var g: int = sim.u_ai_y[u]
		if g == ag or sim.g_cit[g] != 0 or thr[g] != 0:
			continue
		var tok := -1
		for o in sim.n_units:
			if sim.u_side[o] == side and sim.u_state[o] == U_READY and sim.u_cls[o] == UT.CLS_CAV \
					and sim.u_wall[o] == 0 and (sim.u_ai[o] == A_PLAZA or sim.u_ai[o] == A_RESERVE) and not _engaged(sim, o):
				tok = o
				break
		if tok < 0 and sim.u_alive[u] <= kn[AP.S_TOKEN_MEN]:
			sim.u_ai_x[u] = 1  # it stays, as the token
			continue
		if tok >= 0:
			BattleAI._set_mode(sim, tok, A_GATE)
			sim.u_ai_y[tok] = g
			sim.u_ai_x[tok] = 1
		BattleAI._set_mode(sim, u, A_MOUTH)
		sim.u_ai_x[u] = ag
		sim.u_ai_y[u] = 98  # the tail (_compact)
		BattleAI._count(sim, side, AP.C_SIEGE)
	for g in sim.n_gates:
		if g == ag or sim.g_cit[g] != 0 or sim.g_state[g] == GATE_BROKEN or thr[g] == 0:
			continue
		var held := false
		var tail := -1
		for u in sim.n_units:
			if sim.u_side[u] != side or sim.u_state[u] != U_READY:
				continue
			if sim.u_ai[u] == A_GATE and sim.u_ai_y[u] == g and sim.u_ai_x[u] == 0:
				held = true
				break
			if sim.u_ai[u] == A_MOUTH and sim.u_ai_y[u] >= 2 and not _engaged(sim, u) \
					and (tail < 0 or sim.u_ai_y[u] > sim.u_ai_y[tail]):
				tail = u
		if held or tail < 0:
			continue
		BattleAI._set_mode(sim, tail, A_GATE)
		sim.u_ai_y[tail] = g
		BattleAI._count(sim, side, AP.C_SIEGE)


## Foot of ours left in reserve (back from a wall reply, down from a wall)
## join the stack's tail, riders the plaza.
static func _absorb(sim, side: int, ag: int) -> void:
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_ai[u] != A_RESERVE \
				or sim.u_wall[u] != 0 or sim.u_stair[u] != 0:
			continue
		var c: int = sim.u_cls[u]
		if c == UT.CLS_CAV:
			BattleAI._set_mode(sim, u, A_PLAZA)
		elif c == UT.CLS_INF or c == UT.CLS_PIKE:
			BattleAI._set_mode(sim, u, A_MOUTH)
			sim.u_ai_x[u] = ag
			sim.u_ai_y[u] = 98


## Number the stack 0, 1, ... in its order (units not ready: 99, so one
## that rallies joins at the tail); a front being relieved (u_ai_y -1 - k)
## goes back once its relief stands at front post k or fights; with nobody
## holding the plaza, the tail of a stack of three or more goes there.
static func _compact(sim, side: int) -> void:
	var us := PackedInt32Array()
	var ks := PackedInt32Array()
	var plz := 0
	var relieved := -1
	for u in sim.n_units:
		if sim.u_side[u] != side:
			continue
		if sim.u_ai[u] == A_PLAZA and sim.u_state[u] == U_READY:
			plz += 1
		if sim.u_ai[u] != A_MOUTH:
			continue
		if sim.u_state[u] != U_READY:
			sim.u_ai_y[u] = 99
			continue
		var key: int = sim.u_ai_y[u]
		if key < 0:
			relieved = u
			continue
		var at := us.size()
		while at > 0 and ks[at - 1] > key:
			at -= 1
		us.insert(at, u)
		ks.insert(at, key)
	for i in us.size():
		sim.u_ai_y[us[i]] = i
	if relieved < 0 and us.size() > S_ROME_STACK and _rome_plan(sim):
		# (A walled Rome town: a short stack, the rest on the plaza; the
		# whole garrison stacked at the first street mouth won every storm.)
		while us.size() > S_ROME_STACK and not _engaged(sim, us[us.size() - 1]):
			BattleAI._set_mode(sim, us[us.size() - 1], A_PLAZA)
			us.remove_at(us.size() - 1)
			plz += 1
	if relieved >= 0:
		var k: int = -1 - sim.u_ai_y[relieved]
		var nf: int = us[k] if k < us.size() else -1
		var done: bool = nf < 0 or sim.u_fighting[nf] > 0
		if not done:
			var fp := _mouth_post(sim, nf, sim.u_ai_x[nf], AP.of(sim, side))
			done = BattleAI._d(sim.u_ax[nf] - fp.x, sim.u_ay[nf] - fp.y) < 4 * M
		if done:
			_relieved_back(sim, side, relieved)
			return
	if plz == 0 and us.size() >= 3 and not _engaged(sim, us[us.size() - 1]):
		BattleAI._set_mode(sim, us[us.size() - 1], A_PLAZA)


## A relieved front goes back: to the plaza, a foot unit holding it
## fresher than it taking the stack's tail; else to the stack's tail.
static func _relieved_back(sim, side: int, f: int) -> void:
	var rf := _morale_pct(sim, f)
	var p := -1
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_ai[u] == A_PLAZA \
				and sim.u_cls[u] != UT.CLS_CAV and not _engaged(sim, u) and _morale_pct(sim, u) > rf:
			p = u
			break
	var ag: int = sim.u_ai_x[f]
	if p >= 0:
		BattleAI._set_mode(sim, p, A_MOUTH)
		sim.u_ai_x[p] = ag
		sim.u_ai_y[p] = 98
		BattleAI._set_mode(sim, f, A_PLAZA)
	else:
		sim.u_ai_y[f] = 98
	_compact(sim, side)


## Relieve a front (S_ROT_PCT): one fighting with its morale below that %
## of its type's while the first unit behind the fronts is above it by 15
## points: that unit becomes front k and walks up through it (friends pass
## at half speed: the gateway is never left open); the tired one (u_ai_y
## -1 - k) holds until then and goes back (_compact, _relieved_back).
static func _relieve(sim, side: int, kn: PackedInt32Array) -> void:
	var nfr: int = kn[AP.S_MOUTH_FRONTS]
	var fr := PackedInt32Array()
	fr.resize(nfr)
	fr.fill(-1)
	var r := -1
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_ai[u] == A_MOUTH:
			var y: int = sim.u_ai_y[u]
			if y < 0:
				return  # a relief under way
			if y < nfr:
				fr[y] = u
			elif y == nfr:
				r = u
	if r < 0 or _morale_pct(sim, r) < kn[AP.S_ROT_PCT] + 15:
		return
	for k in nfr:
		var f: int = fr[k]
		if f < 0 or _morale_pct(sim, f) >= kn[AP.S_ROT_PCT]:
			continue
		if (sim.u_fighting[f] == 0) != (kn[AP.S_ROT_LULL] != 0):
			continue  # (S_ROT_LULL: only between waves, else only while it fights)
		sim.u_ai_y[f] = -1 - k
		sim.u_ai_y[r] = k
		BattleAI._count(sim, side, AP.C_ROTATION)
		_compact(sim, side)
		return


static func _morale_pct(sim, u: int) -> int:
	return sim.u_morale[u] * 100 / maxi(UT.stat(sim.u_type[u], "morale"), 1)


## Front post k (of S_MOUTH_FRONTS side by side, S_MOUTH_W wide in all) at
## gate g: S_MOUTH_IN inside the wall's inner face, S_MOUTH_BACK further in
## while the gate stands shut (out of the shots at it); z: facing out.
static func _mouth_front(sim, g: int, kn: PackedInt32Array, k: int) -> Vector3i:
	var dir: int = sim.g_dir[g]
	var back: int = sim.wall_t / 2 + kn[AP.S_MOUTH_IN]
	if sim.g_state[g] == GATE_CLOSED:
		back += kn[AP.S_MOUTH_BACK]
	var nfr: int = kn[AP.S_MOUTH_FRONTS]
	var lat: int = (2 * k - (nfr - 1)) * kn[AP.S_MOUTH_W] / (2 * nfr)
	var c := FM.cos_a(dir)
	var s := FM.sin_a(dir)
	return Vector3i(sim.g_x[g] - (c * back + s * lat) / FM.TRIG_ONE, sim.g_y[g] - (s * back - c * lat) / FM.TRIG_ONE, dir)


## Files unit u stands in at its place in the stack (a front: its share of
## S_MOUTH_W) and the depth of its formation then.
static func _stack_files(sim, u: int, kn: PackedInt32Array) -> int:
	var alive: int = maxi(sim.u_alive[u], 1)
	if sim.u_ai_y[u] < kn[AP.S_MOUTH_FRONTS]:
		var w: int = kn[AP.S_MOUTH_W] / kn[AP.S_MOUTH_FRONTS]
		return clampi(w / maxi(UT.stat(sim.u_type[u], "file_sp"), 1), 1, alive)
	return clampi(sim.u_files[u], 1, alive)


static func _stack_depth(sim, u: int, kn: PackedInt32Array) -> int:
	var files := _stack_files(sim, u, kn)
	var ranks: int = (sim.u_alive[u] + files - 1) / files
	return ranks * UT.stat(sim.u_type[u], "rank_sp")


## Unit u's post in the stack at gate g: a front's (u_ai_y below
## S_MOUTH_FRONTS, or -1 - k while relieved: front k's), else behind the
## fronts (the deepest) and every unit before it, 3 m apart, on the gate's
## axis; where that is not open ground of the town, the same distance along
## the way from the gate's inside to the plaza, else the plaza.
static func _mouth_post(sim, u: int, g: int, kn: PackedInt32Array) -> Vector3i:
	var slot: int = sim.u_ai_y[u]
	var nfr: int = kn[AP.S_MOUTH_FRONTS]
	if slot < 0:
		return _mouth_front(sim, g, kn, -1 - slot)
	if slot < nfr:
		return _mouth_front(sim, g, kn, slot)
	var side: int = sim.u_side[u]
	var fd := 0
	var back := 0
	for o in sim.n_units:
		if sim.u_side[o] != side or sim.u_state[o] != U_READY or sim.u_ai[o] != A_MOUTH:
			continue
		var y: int = sim.u_ai_y[o]
		if y >= 0 and y < nfr:
			fd = maxi(fd, _stack_depth(sim, o, kn))
		elif y >= nfr and y < slot:
			back += _stack_depth(sim, o, kn) + 3 * M
	var front := _mouth_front(sim, g, kn, 0)
	var dir: int = sim.g_dir[g]
	var c := FM.cos_a(dir)
	var s := FM.sin_a(dir)
	# (The fronts' middle: front 0 is offset to one side when there are two.)
	var lat0: int = (1 - nfr) * kn[AP.S_MOUTH_W] / (2 * nfr)
	var mx: int = front.x + s * lat0 / FM.TRIG_ONE
	var my: int = front.y - c * lat0 / FM.TRIG_ONE
	back += fd + 3 * M
	var x: int = mx - c * back / FM.TRIG_ONE
	var y2: int = my - s * back / FM.TRIG_ONE
	var piece: int = sim.reach_at(sim.g_ix[g], sim.g_iy[g])
	if _open_at(sim, x, y2, piece):
		return Vector3i(x, y2, dir)
	var px: int = sim.plaza[0]
	var py: int = sim.plaza[1]
	var dx: int = px - sim.g_ix[g]
	var dy: int = py - sim.g_iy[g]
	var l: int = maxi(BattleAI._d(dx, dy), 1)
	var along := mini(back, l)
	x = sim.g_ix[g] + dx * (along / M) / (l / M + 1)
	y2 = sim.g_iy[g] + dy * (along / M) / (l / M + 1)
	if _open_at(sim, x, y2, piece):
		return Vector3i(x, y2, dir)
	return Vector3i(px, py, dir)


## Metres (sim units) point (x, y) lies inside gate g's middle along its
## axis (negative: outside).
static func _inward(sim, g: int, x: int, y: int) -> int:
	return -((x - sim.g_x[g]) * FM.cos_a(sim.g_dir[g]) + (y - sim.g_y[g]) * FM.sin_a(sim.g_dir[g])) / FM.TRIG_ONE


## The stack holds gate g's mouth: g is the side's attacked gate and a
## front of it stands.
static func _mouth_held(sim, side: int, g: int) -> bool:
	if sim.ai_gate[side] != g:
		return false
	var nfr: int = AP.of(sim, side)[AP.S_MOUTH_FRONTS]
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_ai[u] == A_MOUTH and sim.u_ai_y[u] < nfr:
			return true
	return false


static func _open_at(sim, x: int, y: int, piece: int) -> bool:
	return sim.obs_kind(x, y) == MapGen.C_OPEN and (sim.nav_at(x, y) & MapGen.NAV_GROUND) != 0 \
		and sim.reach_at(x, y) == piece


## A unit of the stack (A_MOUTH). A front holds its post across the
## gateway's inner end (its men fight whoever comes through); the others
## attack attackers past the fronts' line within S_MOUTH_REACT of their
## post, else hold it, facing out.
static func _mouth_unit(sim, u: int) -> void:
	var side: int = sim.u_side[u]
	var kn := AP.of(sim, side)
	var g: int = sim.u_ai_x[u]
	var post := _mouth_post(sim, u, g, kn)
	var react: int = kn[AP.S_MOUTH_REACT]
	var front: bool = sim.u_ai_y[u] < kn[AP.S_MOUTH_FRONTS]
	if _engaged(sim, u):
		var et: int = sim.u_target[u]
		if BattleAI._d(sim.u_cx[et] - post.x, sim.u_cy[et] - post.y) < 2 * react:
			return
	if not front:
		# Attackers out of the gateway (inside the wall's inner face) within
		# S_MOUTH_REACT of the front's post: the nearest to this unit.
		var fp := _mouth_front(sim, g, kn, 0)
		var t := -1
		var bd := 0
		var line: int = sim.wall_t / 2 + M
		for o in sim.n_units:
			if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.u_wall[o] != 0:
				continue
			if BattleAI._d(sim.u_cx[o] - fp.x, sim.u_cy[o] - fp.y) >= react \
					or _inward(sim, g, sim.u_cx[o], sim.u_cy[o]) < line:
				continue
			var d := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
			if t < 0 or d < bd:
				t = o
				bd = d
		if t >= 0:
			if sim.u_order[u] != O_ATTACK or sim.u_target[u] != t:
				BattleAI._attack(sim, u, t, 0)
			return
	var width: int = _stack_files(sim, u, kn) * UT.stat(sim.u_type[u], "file_sp")
	var slack := 3 if front else 6
	if sim.u_order[u] == O_MOVE:
		if BattleAI._d(sim.u_dx[u] - post.x, sim.u_dy[u] - post.y) < 2 * M:
			return
	elif BattleAI._d(sim.u_ax[u] - post.x, sim.u_ay[u] - post.y) < slack * M \
			and absi(FM.angle_diff(sim.u_face[u], post.z)) < 64:
		return
	var far := BattleAI._d(sim.u_ax[u] - post.x, sim.u_ay[u] - post.y) > 40 * M
	BattleAI._order(sim, u, {"type": 1, "x": post.x, "y": post.y, "facing": post.z, "width": width,
		"run": 1 if far and sim.u_cls[u] != UT.CLS_PIKE else 0}, 2)


## The plaza reserve (A_PLAZA): attacks attackers within the plaza's
## radius + S_PLAZA_REACT of its middle (the capture never starts while it
## stands), else holds the plaza (several spread 12 m apart).
static func _plaza_unit(sim, u: int) -> void:
	if _engaged(sim, u):
		return
	var side: int = sim.u_side[u]
	var kn := AP.of(sim, side)
	var px: int = sim.plaza[0]
	var py: int = sim.plaza[1]
	var t := _nearest_attacker(sim, u, px, py, sim.plaza[3] + kn[AP.S_PLAZA_REACT], false)
	if t >= 0 and sim.u_wall[t] == 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != t:
			BattleAI._attack(sim, u, t, 1 if BattleAI._dist2(sim, u, t) > 25 * 25 * M * M else 0)
		return
	var k := 0
	for o in u:
		if sim.u_side[o] == side and sim.u_state[o] == U_READY and sim.u_ai[o] == A_PLAZA:
			k += 1
	var ag: int = sim.ai_gate[side]
	var face: int = sim.u_dface[u]
	if ag >= 0:
		face = FM.atan2_a(sim.g_iy[ag] - py, sim.g_ix[ag] - px)
	var lat: int = [0, 12, -12][k % 3] * M
	_go_run(sim, u, px + lat, py + (k / 3) * 12 * M, face, 6,
		1 if BattleAI._d(sim.u_ax[u] - px, sim.u_ay[u] - py) > 40 * M and sim.u_cls[u] != UT.CLS_PIKE else 0)


## An attacking unit u fighting with its men while the unit its attack
## order names is AT_HAND_FAR off (another enemy came at it on the way, in
## the streets): it takes on the nearest enemy unit within AT_HAND_NEAR of
## its box (fight jitter pass, 2026-10-16: a unit kept closing on a target
## 54 m off for a minute while its men fought another). True if so.
static func _at_hand(sim, u: int) -> bool:
	if sim.obs_on == 0 or sim.u_order[u] != O_ATTACK or sim.u_fighting[u] == 0:
		return false
	var t: int = sim.u_target[u]
	if t < 0 or sim.u_state[t] != U_READY or sim._box_gap(u, t) <= AT_HAND_FAR:
		return false
	var best := -1
	var bd := AT_HAND_NEAR
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY or sim.u_wall[o] > 0:
			continue
		var g: int = sim._box_gap(u, o)
		if g < bd:
			bd = g
			best = o
	if best < 0 or best == t:
		return false
	BattleAI._attack(sim, u, best, 0)
	return true


## The stuck watchdog (fight jitter pass, 2026-10-16): unit u (AI, a map
## with buildings or walls) has wanted to get on for WD_T ticks and its
## men's middle has not moved (the sim's u_stuck), while not fighting nor
## shooting nor on a wall or a stair. Once each WD_T of it (`period`: the
## unit thinks once in that many ticks) its order is planned again: an
## attack goes for the nearest other enemy unit its side sees on its own
## ground (none: it halts, and its mode's rule gives it a fresh order from
## where it stands); a move halts so. True if it acted.
static func _watchdog(sim, u: int, period: int) -> bool:
	var k: int = sim.u_stuck[u]
	if k < WD_T or (k - WD_T) % WD_T >= period:
		return false
	var o: int = sim.u_order[u]
	if (o != O_ATTACK and o != O_MOVE) or sim.u_fighting[u] > 0 or sim.u_ftarget[u] >= 0 \
			or sim.u_wall[u] > 0 or sim.u_stair[u] != 0 or sim.u_carry[u] >= 0:
		return false
	sim.stat_ai_wd += 1
	if o == O_ATTACK:
		var t: int = sim.u_target[u]
		var side: int = sim.u_side[u]
		var ru: int = sim.reach_at(sim.u_ax[u], sim.u_ay[u])
		var best := -1
		var bd := 1 << 40
		for e in sim.n_units:
			if e == t or sim.u_side[e] == side or sim.u_state[e] != U_READY or sim.u_wall[e] > 0 \
					or sim.hidden_from(e, side):
				continue
			if ru >= 0 and sim.reach_at(sim.u_cx[e], sim.u_cy[e]) != ru:
				continue
			var d := BattleAI._d(sim.u_cx[e] - sim.u_cx[u], sim.u_cy[e] - sim.u_cy[u])
			if d < bd:
				bd = d
				best = e
		if best >= 0:
			BattleAI._attack(sim, u, best, 0)
			return true
	BattleAI._order(sim, u, {"type": ORDER_HALT}, 5)
	return true


## Missile unit u is being fallen back by the sim's skirmish rule: the AI gives it no order meanwhile (BattleAI.skirm_back,
## moved there for the field's missile screen, docs/AI.md 95; the fight jitter pass, 2026-10-16).
static func _skirm_back(sim, u: int) -> bool:
	return BattleAI.skirm_back(sim, u)


## Unit u is fighting a ready enemy it was ordered at.
static func _engaged(sim, u: int) -> bool:
	if sim.u_order[u] != O_ATTACK or sim.u_fighting[u] == 0:
		return false
	var t: int = sim.u_target[u]
	return t >= 0 and sim.u_state[t] == U_READY


## Move back to (x, y) unless within `slack` metres of it already.
static func _go_home(sim, u: int, x: int, y: int, face: int, slack: int) -> void:
	if sim.u_order[u] == O_MOVE:
		if BattleAI._d(sim.u_dx[u] - x, sim.u_dy[u] - y) < 4 * M:
			return
	elif BattleAI._d(sim.u_ax[u] - x, sim.u_ay[u] - y) < slack * M:
		return
	BattleAI._move(sim, u, x, y, face, BattleAI._width(sim, u), 0, 2)


## As _go_home, at the run if `run`.
static func _go_run(sim, u: int, x: int, y: int, face: int, slack: int, run: int) -> void:
	if sim.u_order[u] == O_MOVE:
		if BattleAI._d(sim.u_dx[u] - x, sim.u_dy[u] - y) < 4 * M and sim.u_run[u] == run:
			return
	elif BattleAI._d(sim.u_ax[u] - x, sim.u_ay[u] - y) < slack * M:
		return
	BattleAI._order(sim, u, {"type": 1, "x": x, "y": y, "facing": face, "width": BattleAI._width(sim, u),
		"run": run}, 2)


## Nearest ready attacking unit (not routing) within r of (x, y); inside the
## settlement only if `inside`.
static func _nearest_attacker(sim, u: int, x: int, y: int, r: int, inside: bool) -> int:
	var best := -1
	var best_d := r
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY or sim.hidden_from(o, sim.u_side[u]):
			continue
		if sim.shp_on != 0 and sim.is_ship(o):
			continue  # (a hull on the water: nobody walks at her)
		var d := BattleAI._d(sim.u_cx[o] - x, sim.u_cy[o] - y)
		if d > best_d:
			continue
		if inside and (sim.veg_bits(sim.u_cx[o], sim.u_cy[o]) & MapGen.V_URBAN) == 0:
			continue
		best = o
		best_d = d
	return best


# ------------------------------------------------------------- attackers ---

static func _attacker(sim, u: int) -> void:
	var side: int = sim.u_side[u]
	var phase: int = sim.ai_phase[side]
	var cls: int = sim.u_cls[u]
	# Badly mauled: fall back once (as in the field).
	var mode: int = sim.u_ai[u]
	var kn := AP.of(sim, side)
	if mode != BattleAI.A_RETIRE and sim.u_alive[u] * 100 < sim.u_count0[u] * kn[AP.RETIRE_ALIVE_PCT] \
			and sim.u_morale[u] < kn[AP.RETIRE_MORALE]:
		BattleAI._retire(sim, u)
		return
	if mode == BattleAI.A_RETIRE:
		if sim.tick - sim.u_ai_t[u] < kn[AP.RETIRE_TICKS] or sim.u_order[u] != O_NONE:
			return
		if sim.u_routs[u] == 0 and sim.u_alive[u] * 100 < sim.u_count0[u] * kn[AP.RETIRE_ALIVE_PCT]:
			BattleAI._count(sim, side, AP.C_SAVED)
		BattleAI._set_mode(sim, u, A_WAIT)
	if sim.n_eq > 0 and sim.u_ai[u] == A_RAM and _att_ram(sim, u, phase):
		return
	if sim.n_eq > 0 and sim.u_ai[u] == A_MANTLET and _att_mantlet(sim, u, phase):
		return
	if sim.amph_on != 0 and _harbour_att(sim, u, phase, kn):
		return  # (amphibious units by water through the sea gate: docs/AI.md 50)
	if cls == UT.CLS_ART:
		_att_art(sim, u, phase)
	elif cls == UT.CLS_CAV:
		_att_cav(sim, u, phase)
	elif cls == UT.CLS_MISSILE:
		_att_missile(sim, u, phase)
	else:
		_att_foot(sim, u, phase)


## A point `out` from gate g's face along its outward direction, `lat`
## to the side; clamped into the field.
static func _gate_point(sim, g: int, out: int, lat: int) -> Vector2i:
	var dir: int = sim.g_dir[g]
	var c := FM.cos_a(dir)
	var s := FM.sin_a(dir)
	var f: Vector2i = sim.gate_face(g)
	var x: int = f.x + (c * out - s * lat) / FM.TRIG_ONE
	var y: int = f.y + (s * out + c * lat) / FM.TRIG_ONE
	return Vector2i(clampi(x, 8 * M, sim.field_w - 8 * M), clampi(y, 8 * M, sim.field_h - 8 * M))


## Rank of unit u among its side's ready units of the same role (0, 1, ...)
## and how many there are: spreads them along a line.
static func _rank(sim, u: int, same: Callable) -> Vector2i:
	var k := 0
	var n := 0
	for o in sim.n_units:
		if sim.u_side[o] != sim.u_side[u] or sim.u_state[o] != U_READY or not same.call(o):
			continue
		if o < u:
			k += 1
		n += 1
	return Vector2i(k, n)


static func _spread(k: int, n: int, gap: int) -> int:
	return (k * 2 - (n - 1)) * gap / 2


static func _att_art(sim, u: int, phase: int) -> void:
	var side: int = sim.u_side[u]
	var kn := AP.of(sim, side)
	BattleAI._set_mode(sim, u, A_SART)
	var ty: int = sim.u_type[u]
	var full: int = sim.u_neng[u] * UT.stat(ty, "m_ammo")
	# Refilling or getting into / out of it: as in the field.
	if sim.u_refill[u] != 0:
		if BattleAI._art_threatened(sim, u) or sim.u_ammo[u] * 100 >= full * kn[AP.REFILL_FULL_PCT]:
			BattleAI._order(sim, u, {"type": ORDER_REFILL, "on": 0}, 23)
		return
	if sim.u_rprog[u] > 0:
		return
	if sim.u_ammo[u] * 100 <= full * kn[AP.REFILL_LOW_PCT] and BattleAI._can_refill(sim, u) and not BattleAI._art_threatened(sim, u) \
			and sim.u_order[u] != O_MOVE:
		BattleAI._order(sim, u, {"type": ORDER_REFILL, "on": 1}, 23)
		return
	var g: int = sim.ai_gate[side]
	var carried := UT.stat(ty, "carried") != 0
	var left := carried and kn[AP.S_LART_PCT] <= 0  # (Easy: left where they stand, firing at will)
	if left:
		g = -1
	if phase == SP_APPROACH and g >= 0 and sim.g_state[g] == GATE_CLOSED and sim.u_ammo[u] > 0:
		var rk := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_ART \
			and (UT.stat(sim.u_type[o], "carried") != 0) == carried)
		var lat := _spread(rk.x, rk.y, kn[AP.S_ART_SPREAD])
		var out: int = kn[AP.S_ART_OUT]
		if carried:
			out = mini(out, int(sim.t_m_range[ty]) * kn[AP.S_LART_PCT] / 100)
		var spot := _gate_point(sim, g, out, lat)
		# Battering the wall by the gate (docs/AI.md 35): before the stretch.
		var bsg := _batter_for(sim, u, g, kn, false)
		var aim: Vector2i = sim.ws_aim(bsg, UT.stat(ty, "m_kind") != 1) if bsg >= 0 else Vector2i(sim.g_x[g], sim.g_y[g])
		if bsg >= 0:
			# (From the gate's firing line when it reaches: a lobbing engine
			# always, a flat gun with a clear line from there; else before
			# the stretch. Moving across the walls' front cost a polis stone
			# battery its crew to the towers' engines.)
			var lob := UT.stat(ty, "m_kind") != 1
			var gd := BattleAI._d(aim.x - spot.x, aim.y - spot.y)
			if gd > int(sim.t_m_range[ty]) * 85 / 100 or (not lob and sim.lof_block(spot.x, spot.y,
					sim.height_at(spot.x, spot.y) + 1536, aim.x, aim.y, sim.height_at(aim.x, aim.y) + 1024, 0, 0, 8192) >= 0):
				spot = _batter_spot(sim, u, bsg, mini(out, int(sim.t_m_range[ty]) * 85 / 100), lat)
		elif UT.stat(ty, "m_kind") == 1:
			# Bolts need a clear flat line to the gate: try further aside.
			var f: Vector2i = sim.gate_face(g)
			for off in [0, 20, -20, 40, -40]:
				var cand := _gate_point(sim, g, out, lat + off * M)
				if sim.lof_block(cand.x, cand.y, sim.height_at(cand.x, cand.y) + 1536, f.x, f.y,
						sim.height_at(f.x, f.y) + 1024, 0, 0, 8192) < 0:
					spot = cand
					break
		if BattleAI._d(sim.u_ax[u] - spot.x, sim.u_ay[u] - spot.y) > 12 * M:
			if sim.u_order[u] != O_MOVE or BattleAI._d(sim.u_dx[u] - spot.x, sim.u_dy[u] - spot.y) > 6 * M:
				var face := FM.atan2_a(aim.y - spot.y, aim.x - spot.x)
				BattleAI._move(sim, u, spot.x, spot.y, face, BattleAI._width(sim, u), 0, 6)
			return
		if carried and _lart_wall_target(sim, u, g, kn):
			return
		if kn[AP.SK_WALL_ART] > 0 and _sk_wall_target(sim, u, g, kn):
			return
		if sim.sg_on != 0 and kn[AP.S_COUNTER_BAT] > 0:
			var tw := _tower_near_gate(sim, u, g, kn[AP.S_COUNTER_BAT], true)
			if tw >= 0:
				if sim.u_order[u] != O_ATTACK or sim.u_target[u] != tw:
					BattleAI._attack(sim, u, tw, 0)
				return
		if bsg >= 0:
			if sim.u_order[u] != O_ATTACK or sim.u_gtarget[u] != -2 - bsg:
				BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "wall": bsg, "run": 0}, 0)
				BattleAI._count(sim, side, AP.C_SIEGE)
			return
		if sim.u_order[u] != O_ATTACK or sim.u_gtarget[u] != g:
			BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": g, "run": 0}, 0)
		return
	if phase == SP_ASSAULT and g >= 0 and sim.u_ammo[u] > 0 and not left and _wall_breach(sim, side) < 0:
		# The gate fell first: a stretch already battered is finished off
		# (a second way in), from where the battery stands (docs/AI.md 35).
		var asg := _batter_for(sim, u, g, kn, false)
		if asg >= 0 and sim.ws_hp[asg] < sim.ws_hp0[asg]:
			var aa: Vector2i = sim.ws_aim(asg, UT.stat(ty, "m_kind") != 1)
			if BattleAI._d(aa.x - sim.u_cx[u], aa.y - sim.u_cy[u]) < int(sim.t_m_range[ty]) * kn[AP.S_ART_REACH_PCT] / 100:
				if sim.u_order[u] != O_ATTACK or sim.u_gtarget[u] != -2 - asg:
					BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "wall": asg, "run": 0}, 0)
				return
	var cg: int = sim.cit_gate
	if sim.fort_on != 0 and sim.ai_fort[side] != 2:
		cg = -1  # (taking the town round the fort: the guns are for the town's defenders)
	if phase == SP_ASSAULT and cg >= 0 and sim.g_state[cg] == GATE_CLOSED and sim.u_ammo[u] > 0 and not left:
		# The citadel's gate, if it is within reach from here (or the
		# citadel's or the fort's wall beside it: battering, docs/AI.md 35).
		var csg := _batter_for(sim, u, cg, kn, true)
		var f: Vector2i = sim.ws_aim(csg, UT.stat(ty, "m_kind") != 1) if csg >= 0 else sim.gate_face(cg)
		var dcg := BattleAI._d(f.x - sim.u_cx[u], f.y - sim.u_cy[u])
		var reach: int = int(sim.t_m_range[ty]) * kn[AP.S_ART_REACH_PCT] / 100
		if dcg < reach:
			if csg >= 0:
				if sim.u_order[u] != O_ATTACK or sim.u_gtarget[u] != -2 - csg:
					BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "wall": csg, "run": 0}, 0)
					BattleAI._count(sim, side, AP.C_SIEGE)
				return
			if sim.u_order[u] != O_ATTACK or sim.u_gtarget[u] != cg:
				BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": cg, "run": 0}, 0)
			return
		# Out of reach: bring the battery up (through the breach if need be)
		# to 70 % of its range from the citadel's gate.
		var want := int(sim.t_m_range[ty]) * kn[AP.S_ART_CLOSE_PCT] / 100
		var spot := Vector2i(f.x + (sim.u_cx[u] - f.x) * want / maxi(dcg, 1),
			f.y + (sim.u_cy[u] - f.y) * want / maxi(dcg, 1))
		if sim.u_order[u] != O_MOVE or BattleAI._d(sim.u_dx[u] - spot.x, sim.u_dy[u] - spot.y) > 8 * M:
			BattleAI._move(sim, u, spot.x, spot.y, FM.atan2_a(f.y - spot.y, f.x - spot.x), BattleAI._width(sim, u), 0, 6)
		return
	if phase == SP_ASSAULT and not left and _batter_bld(sim, u, kn):
		return  # (a held building on the storm's route: battered down, Use now; docs/AI.md 39)
	if phase == SP_ASSAULT and not left and kn[AP.S_TOWER_HIT] != 0 and sim.u_ammo[u] > 0 and sim.TOWERS_FALL != 0:
		# Towers that fall (docs/AI.md 75): the tower beside the breach that still covers it is brought down.
		var tc := _tower_cover(sim, _wall_breach(sim, side))
		if tc >= 0 and _tower_shot_ok(sim, u, kn, tc):
			var ta: Vector2i = sim.tw_aim(tc, UT.stat(ty, "m_kind") != 1)
			if BattleAI._d(ta.x - sim.u_cx[u], ta.y - sim.u_cy[u]) < int(sim.t_m_range[ty]) * kn[AP.S_ART_REACH_PCT] / 100:
				if sim.u_order[u] != O_ATTACK or sim.u_gtarget[u] != TWR_TGT - tc:
					BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "tower": tc, "run": 0}, 0)
					BattleAI._count(sim, side, AP.C_SIEGE)
				return
	if sim.fort_on != 0 and sim.ai_fort[side] == 1 and not left and sim.u_gtarget[u] < 0 and _town_gun(sim, u):
		return
	# No gate to shoot: fire at will from where it stands.
	if sim.u_order[u] == O_ATTACK and sim.u_gtarget[u] != -1:
		BattleAI._order(sim, u, {"type": 3}, 22)  # halt
	if sim.u_fire[u] == 0:
		BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)


## The fort towns tuned (docs/AI.md 72, AP.S_FORT_ANSWER): attacking unit u,
## a ready shooter with shot left and a flat weapon, answers the West fort's
## walk over the town (the fort overwatches the plaza since 2026-11-05):
## its storm counts a fort wall unit in its reach and line of fire as a
## target, FORT_ANSWER_PUSH farther than a defender in the streets.
static func _fort_answer(sim, u: int, kn: PackedInt32Array) -> bool:
	if kn[AP.S_FORT_ANSWER] == 0 or sim.fort_on == 0 or sim.u_side[u] == sim.city_def:
		return false
	return sim.u_cls[u] == UT.CLS_MISSILE and sim.u_ammo[u] > 0 and UT.stat(sim.u_type[u], "m_arc") == 0


## Taking the town round a West fort (ai_fort 1; forts leftovers): attacking
## battery u shoots the town's defenders, not the fort's (docs/AI.md 29):
## the nearest ready defending unit off the fort it reaches and may shoot
## safely (fire at will off); none such: it holds its fire. Always true.
static func _town_gun(sim, u: int) -> bool:
	var side: int = sim.u_side[u]
	var mn := UT.stat(sim.u_type[u], "m_min")
	var rng: int = sim.mrange(u)
	var fans: bool = AP.of(sim, side)[AP.S_FORT_ANSWER] != 0
	var best := -1
	var bd := 0
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.u_alive[o] <= 0 or sim.hidden_from(o, side) \
				or sim.is_tower(o):
			continue
		if sim.in_fort(o) and not (fans and sim.u_wall[o] > 0):
			continue  # (the fort's men left be; S_FORT_ANSWER: its walk is shot at)
		if not sim._art_in_range(u, o, mn, rng):
			continue
		var d: int = sim._unit_dist(u, o)
		if best >= 0 and d >= bd:
			continue
		if not sim.art_safe(u, o):
			continue
		best = o
		bd = d
	if best >= 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != best:
			BattleAI._attack(sim, u, best, 0)
		if sim.u_fire[u] != 0:
			BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 0}, 21)
		return true
	if sim.u_order[u] == O_ATTACK:
		BattleAI._order(sim, u, {"type": 3}, 22)  # (its target gone: halt)
	if sim.u_fire[u] != 0:
		BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 0}, 21)
	return true


## A carried battery (scorpions) at the attacked gate g: it shoots the
## nearest-to-the-gate wall unit of the enemy within S_LART_WALL_R of it
## that it can reach; false when there is none (it shoots the gate).
static func _lart_wall_target(sim, u: int, g: int, kn: PackedInt32Array) -> bool:
	var wr: int = kn[AP.S_LART_WALL_R]
	if wr <= 0:
		return false
	var side: int = sim.u_side[u]
	var ty: int = sim.u_type[u]
	var rng := int(sim.t_m_range[ty])
	var mn := UT.stat(ty, "m_min")
	var best := -1
	var bd := 0
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.u_wall[o] == 0 or sim.u_alive[o] <= 0:
			continue
		var d := BattleAI._d(sim.u_cx[o] - sim.g_x[g], sim.u_cy[o] - sim.g_y[g])
		if d > wr or not sim._art_in_range(u, o, mn, rng):
			continue
		if best < 0 or d < bd:
			best = o
			bd = d
	if best < 0:
		return false
	if sim.u_order[u] != O_ATTACK or sim.u_target[u] != best:
		BattleAI._attack(sim, u, best, 0)
	return true


## Working batteries with shots left on side `side` (not the carried ones:
## scorpions do not batter a gate down).
static func _art_ready(sim, side: int) -> bool:
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_cls[u] == UT.CLS_ART \
				and UT.stat(sim.u_type[u], "carried") == 0 and (sim.u_ammo[u] > 0 or sim.u_reserve[u] > 0):
			for k in sim.u_neng[u]:
				if sim.e_state[sim.u_eng0[u] + k] == 0:
					return true
	return false


## Rank of foot unit u among its side's ready foot by distance to (x, y)
## (ties: index).
static func _near_rank(sim, u: int, x: int, y: int) -> int:
	var du := BattleAI._d(sim.u_cx[u] - x, sim.u_cy[u] - y)
	var k := 0
	for o in sim.n_units:
		if o == u or sim.u_side[o] != sim.u_side[u] or sim.u_state[o] != U_READY:
			continue
		var c: int = sim.u_cls[o]
		if c != UT.CLS_INF and c != UT.CLS_PIKE:
			continue
		var d := BattleAI._d(sim.u_cx[o] - x, sim.u_cy[o] - y)
		if d < du or (d == du and o < u):
			k += 1
	return k


## Foot units that hack at the gate: heavy first, then light, spears, pikes
## (by unit index within a type); two of them, or every one once the
## attackers have no battery left.
static func _hack_rank(sim, u: int) -> int:
	var b := UT.base_of(sim.u_type[u])
	var key := 3
	if b == UT.HEAVY:
		key = 0
	elif b == UT.LIGHT:
		key = 1
	elif b == UT.SPEAR:
		key = 2
	var k := 0
	for o in sim.n_units:
		if o == u or sim.u_side[o] != sim.u_side[u] or sim.u_state[o] != U_READY:
			continue
		var c: int = sim.u_cls[o]
		if c != UT.CLS_INF and c != UT.CLS_PIKE:
			continue
		if sim.n_eq > 0 and (sim.u_ai[o] == A_LADDER or sim.u_ai[o] == A_RAM):
			continue
		var bo := UT.base_of(sim.u_type[o])
		var ko := 3
		if bo == UT.HEAVY:
			ko = 0
		elif bo == UT.LIGHT:
			ko = 1
		elif bo == UT.SPEAR:
			ko = 2
		if ko < key or (ko == key and o < u):
			k += 1
	return k


static func _att_foot(sim, u: int, phase: int) -> void:
	var side: int = sim.u_side[u]
	var kn := AP.of(sim, side)
	if phase == SP_PURSUE:
		var r := _router(sim, u, kn[AP.S_FOOT_ROUTER_R])
		if r >= 0:
			if sim.u_order[u] != O_ATTACK or sim.u_target[u] != r:
				BattleAI._attack(sim, u, r, 1)
				BattleAI._count(sim, side, AP.C_INF_CHASE)
			return
		_storm(sim, u)
		return
	if phase == SP_ASSAULT:
		if sim.fort_on != 0 and sim.n_eq > 0 and sim.u_ai[u] == A_LADDER:
			_escalade(sim, u, sim.cit_gate, kn)  # (storming the fort)
			return
		_storm(sim, u)
		return
	var g: int = sim.ai_gate[side]
	if g < 0:
		return
	if sim.n_eq > 0 and sim.u_ai[u] == A_LADDER:
		_escalade(sim, u, g, kn)
		return
	if sim.n_eq > 0 and sim.u_carry[u] >= 0:
		BattleAI._order(sim, u, {"type": ORDER_DROP}, 24)  # (nothing to do with it)
		return
	# Hack at the gate: with no battery from the start, else after a while
	# of bombardment.
	var hackers: int = kn[AP.S_HACKERS]
	if not _art_ready(sim, side):
		hackers = 99 if sim.tick - sim.ai_t[side] > 2 * kn[AP.S_HACK_AFTER] else kn[AP.S_HACKERS]
	elif sim.tick - sim.ai_t[side] < kn[AP.S_HACK_AFTER]:
		hackers = 0
	if sim.n_eq > 0 and _ram_avail(sim, side) >= 0:
		hackers = 0  # the ram breaks the gate
	if not sim.gate_hackable(sim, g):
		hackers = 0  # iron-bound: nobody hacks at it
	if _hack_rank(sim, u) < hackers:
		BattleAI._set_mode(sim, u, A_HACK)
		if _engaged(sim, u):
			return
		if sim.u_gtarget[u] != g:
			var far := BattleAI._d(sim.u_cx[u] - sim.g_ox[g], sim.u_cy[u] - sim.g_oy[g]) > kn[AP.S_HACK_RUN]
			BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": g,
				"run": 1 if far and sim.u_cls[u] != UT.CLS_PIKE else 0}, 0)
		return
	BattleAI._set_mode(sim, u, A_WAIT)
	# Defenders outside the walls near us: fight them.
	var t := _nearest_outside(sim, u, kn[AP.S_OUTSIDE_R])
	if t >= 0:
		if not _engaged(sim, u):
			BattleAI._attack(sim, u, t, 1)
		return
	var rk := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_INF or sim.u_cls[o] == UT.CLS_PIKE)
	var spot := _gate_point(sim, g, kn[AP.S_STAGE_OUT], _spread(rk.x, rk.y, kn[AP.S_FOOT_SPREAD]))
	var face := FM.atan2_a(sim.g_y[g] - spot.y, sim.g_x[g] - spot.x)
	_go_home(sim, u, spot.x, spot.y, face, 10)


## Nearest ready defender unit (not on a wall) outside the settlement
## within r of unit u.
static func _nearest_outside(sim, u: int, r: int) -> int:
	var best := -1
	var best_d := r
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY or sim.u_wall[o] > 0:
			continue
		if (sim.veg_bits(sim.u_cx[o], sim.u_cy[o]) & MapGen.V_URBAN) != 0 or (sim.shp_on != 0 and sim.is_ship(o)):
			continue
		var d := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
		if d < best_d:
			best = o
			best_d = d
	return best


## Assault: attack a defender (not on a wall) within STORM_R, else make for
## the plaza (an open town: first the street mouth given to this unit).
static func _storm(sim, u: int) -> void:
	BattleAI._set_mode(sim, u, A_STORM)
	var shold: int = BattleAI.storm_hold(sim, sim.u_side[u])
	if shold > 0 and sim.u_adv[u] == ADV_HOLD:
		# (A storming shooter halted on its attack-move, docs/AI.md 96: count its halted ticks, a think period at each
		# storm think; at the allowance, and nobody on it hand to hand, it presses on to the attack-move's point by
		# the plain order of the march that gave it.)
		if sim.u_shold[u] < shold:
			sim.u_shold[u] += AP.of(sim, sim.u_side[u])[AP.UNIT_THINK]
			sim.shold_used = 1
		if sim.u_shold[u] >= shold and sim.u_fighting[u] == 0:
			var o := {"type": 1, "x": sim.u_advx[u], "y": sim.u_advy[u], "facing": sim.u_advf[u],
				"width": sim.u_advw[u], "run": sim.u_advr[u] & 1}
			if sim.n_outer == 0 and sim.u_ai_x[u] == 0:
				o["ground"] = 1  # (the street mouth's march: BattleAI._move's order)
				BattleAI._order(sim, u, o, 4)
			else:
				BattleAI._order(sim, u, o, 2)  # (the plaza's: _go_run's)
			return
	if sim.n_eq > 0 and sim.u_carry[u] >= 0:
		BattleAI._order(sim, u, {"type": ORDER_DROP}, 24)  # put it down to fight
		return
	if _at_hand(sim, u) or _engaged(sim, u):
		return
	if _breach_go(sim, u, AP.of(sim, sim.u_side[u])):
		return  # (in through the breach first: docs/AI.md 35)
	if _street_ai(sim, sim.u_side[u]) and _street_row(sim, u) and sim.t_cover[sim.u_otype[u]] == 0 \
			and sim.u_cls[u] != UT.CLS_CAV and _sp_wait(sim, u):
		return  # (a strongpoint ahead: the skirmishers wear it down first, C7)
	var kn := AP.of(sim, sim.u_side[u])
	if kn[AP.MK_BASE + AP.M_CHASE] > 0 and (sim.u_order[u] != O_ATTACK or sim.u_target[u] < 0 \
			or sim.u_state[sim.u_target[u]] != U_ROUTING):
		# Mistake: storming foot run after a routing defender near them.
		var r := _router(sim, u, kn[AP.S_STORM_R])
		if r >= 0 and BattleAI._mistake(sim, sim.u_side[u], AP.M_CHASE, kn):
			BattleAI._attack(sim, u, r, 1)
			BattleAI._count(sim, sim.u_side[u], AP.C_INF_CHASE)
			return
	var spread: int = kn[AP.S_SPREAD]
	var best := -1
	var best_d: int = kn[AP.S_STORM_R]
	# At the plaza with it still contested: go for the nearest defender off
	# the walls wherever he is (no stand-off at the plaza).
	# (All out, the units still go for the plaza when no defender is near:
	# hunting the last defenders all over the town let them hold out.)
	var hunt_r: int = sim.plaza[3] + kn[AP.S_PLAZA_HUNT]
	if sim.u_order[u] == O_ATTACK and sim.u_target[u] >= 0 and sim.u_state[sim.u_target[u]] == U_READY:
		# (Hunting already: on 2 x S_PLAZA_HUNT further out, so a unit
		# going after a defender does not turn back to the plaza at its edge
		# and then for the defender again every second think, its anchor
		# swinging 0.1 m a tick: fight jitter pass, 2026-10-16.)
		hunt_r += 2 * kn[AP.S_PLAZA_HUNT]
	if BattleAI._d(sim.u_cx[u] - sim.plaza[0], sim.u_cy[u] - sim.plaza[1]) < hunt_r \
			and sim.cap_t == 0:
		best_d = 1 << 30
	var cg: int = sim.cit_gate
	var cit_shut: bool = cg >= 0 and sim.g_state[cg] == GATE_CLOSED and not _cit_breached(sim)
	var fort_skip: bool = sim.fort_on != 0 and sim.ai_fort[sim.u_side[u]] != 2
	# (S_LOF_PICK, docs/AI.md 66: a flat-weapon shooter with shot left counts a
	# defender it has no line of fire to S_LOF_PUSH farther: those it can hit
	# first, as BattleAI's LOF_PICK in the field.)
	var lofk: bool = kn[AP.S_LOF_PICK] != 0 and sim.obs_on != 0 and sim.u_cls[u] == UT.CLS_MISSILE and sim.u_ammo[u] > 0 \
		and UT.stat(sim.u_type[u], "m_arc") == 0
	var lrng: int = sim.mrange(u) if lofk else 0
	# (Suppression, docs/AI.md 69: storming foot count a pinned defender SUPP_PULL nearer: it cannot charge them and
	# fires little, so they go in on it while the shooters hold it.)
	var spull: bool = kn[AP.SUPP_FLANK_PCT] > 0 and sim.sup_on != 0 and sim.u_cls[u] != UT.CLS_MISSILE
	# (S_FORT_ANSWER, docs/AI.md 72: a shooter with shot left answers the fort's walk over the town.)
	var fans: bool = _fort_answer(sim, u, kn)
	var frng: int = sim.mrange(u) if fans else 0
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY:
			continue
		if sim.u_wall[o] > 0:
			if not fans or not sim.in_fort(o) or sim.is_tower(o) or sim.hidden_from(o, sim.u_side[u]):
				continue
			var dw := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
			if dw > frng or not sim.lof_units(u, o):
				continue
			dw += FORT_ANSWER_PUSH
			if dw < best_d:
				best = o
				best_d = dw
			continue
		if cit_shut and BattleAI._d(sim.u_cx[o] - sim.cit_x, sim.u_cy[o] - sim.cit_y) < sim.cit_r:
			continue  # behind the citadel's shut gate
		if fort_skip and sim.in_fort(o):
			continue  # (a West fort left be: the town is the prize)
		if sim.shp_on != 0 and sim.is_ship(o):
			continue  # (a hull on the water: nobody walks at her)
		var d := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
		if sim.occ_on != 0 and sim.u_occ[o] > 0 and sim.u_cls[u] != UT.CLS_MISSILE:
			d = maxi(d - OCC_STORM_PULL, 0)  # (slice 2c: a held house is cleared first, at its door)
		if spull and sim.u_sus[o] == BattleAI.SUPP_PINNED:
			d = maxi(d - SUPP_PULL, 0)
		if d >= best_d:
			continue
		# Spread out: every other unit of ours already on it counts as 25 m
		# more (a whole army queuing on one unit jams the streets).
		var crowd := 0
		for f in sim.n_units:
			if f != u and sim.u_side[f] == sim.u_side[u] and sim.u_state[f] == U_READY \
					and sim.u_order[f] == O_ATTACK and sim.u_target[f] == o:
				crowd += 1
		d += crowd * spread
		if lofk and d < best_d and d <= lrng + crowd * spread and not sim.lof_units(u, o):
			d += S_LOF_PUSH
		if d < best_d:
			best = o
			best_d = d
	if best >= 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != best:
			# (A walled Rome town: the storm's foot, pikes aside, run in from
			# outside the houses, so the column does not file through the
			# gateway under the walls' shot; Rome walls pass.)
			var run_in: bool = sim.u_cls[u] != UT.CLS_PIKE and _rome_plan(sim) \
					and (sim.veg_bits(sim.u_cx[u], sim.u_cy[u]) & MapGen.V_URBAN) == 0
			BattleAI._attack(sim, u, best, 1 if best_d < kn[AP.S_STORM_RUN] or run_in else 0)
		return
	if sim.fort_on != 0 and sim.ai_fort[sim.u_side[u]] == 2 and sim.fort_taken == 0 and _fort_party(sim, u):
		# (Storming the fort: over its walls, or in by its broken gate: hold
		# its parade till it falls; slice 2c.)
		var rkf := _rank(sim, u, func(o): return sim.u_ai[o] == A_STORM and _fort_party(sim, o))
		var fp: Vector2i = sim.open_snap(sim, sim.cit_x + _spread(rkf.x % 3, mini(rkf.y, 3), 6 * M), sim.cit_y, sim._ground_mask(u))
		_go_run(sim, u, fp.x, fp.y, sim.u_dface[u], 5, 1)
		return
	if cit_shut and sim.fort_on == 0:
		# The citadel is shut: the three foot units nearest its gate hack at
		# it if swords can break it (walls 0-1) and no ram is coming (the
		# army gives the ram to a unit: _assign_equip); the rest gather before
		# it, out of bow shot when nobody can hurt the gate (they wait for
		# the ram, or for the defenders to come out).
		var c: int = sim.u_cls[u]
		var hack: bool = sim.gate_hackable(sim, cg) and (sim.n_eq == 0 or _ram_avail(sim, sim.u_side[u]) < 0)
		if hack and (c == UT.CLS_INF or c == UT.CLS_PIKE) and _near_rank(sim, u, sim.g_x[cg], sim.g_y[cg]) < kn[AP.S_CIT_HACKERS]:
			if sim.u_gtarget[u] != cg:
				BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": cg, "run": 0}, 0)
			return
		var rkc := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_INF or sim.u_cls[o] == UT.CLS_PIKE)
		var gath: int = kn[AP.S_CIT_GATHER] if hack else maxi(kn[AP.S_CIT_GATHER], kn[AP.S_CIT_WAIT])
		var cspot := _gate_point(sim, cg, gath, _spread(rkc.x % 5, mini(rkc.y, 5), kn[AP.S_CIT_SPREAD]))
		var cface := FM.atan2_a(sim.g_y[cg] - cspot.y, sim.g_x[cg] - cspot.x)
		_go_home(sim, u, cspot.x, cspot.y, cface, 8)
		return
	if kn[AP.SK_STORM_STAGGER] != 0 and _sk_storm_wait(sim, u, kn):
		return
	var px: int = sim.plaza[0]
	var py: int = sim.plaza[1]
	if sim.n_outer == 0 and sim.u_ai_x[u] == 0:
		# Open town: by the streets, shared out.
		var lay: Dictionary = sim.map_info["city"]
		var mouths: Array = lay.get("mouths", [])
		if not mouths.is_empty():
			var rk := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_INF or sim.u_cls[o] == UT.CLS_PIKE)
			var st: Array = mouths[rk.x % mouths.size()]
			var mx: int = int(st[0]) * M
			var my: int = int(st[1]) * M
			var inner: bool = sim.wt_on != 0 and BattleAI._d(sim.u_ax[u] - px, sim.u_ay[u] - py) < BattleAI._d(mx - px, my - py)
			if BattleAI._d(sim.u_ax[u] - mx, sim.u_ay[u] - my) > 15 * M and not inner:
				var f := FM.atan2_a(py - my, px - mx)
				if _storm_adv(sim, u, mx, my, f, 0, 4, 1):
					return  # (a shooter: on an attack-move, docs/AI.md 96)
				if sim.u_order[u] != O_MOVE or BattleAI._d(sim.u_dx[u] - mx, sim.u_dy[u] - my) > 6 * M:
					BattleAI._move(sim, u, mx, my, f, BattleAI._width(sim, u), 0, 3)
				return
			sim.u_ai_x[u] = 1
	# Into the plaza (spread a little so several units fit).
	var rk2 := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_INF or sim.u_cls[o] == UT.CLS_PIKE)
	var off: int = _spread(rk2.x % 4, mini(rk2.y, 4), sim.plaza[2] / 2)
	var tx: int = px + off
	var ty: int = py
	var far := BattleAI._d(tx - sim.u_ax[u], ty - sim.u_ay[u])
	var face: int = FM.atan2_a(ty - sim.u_ay[u], tx - sim.u_ax[u]) if far > 10 * M else sim.u_face[u]
	# Run while no defender is near (pikes walk: running breaks their order).
	var run := 1 if far > kn[AP.S_PLAZA_RUN] and sim.u_cls[u] != UT.CLS_PIKE else 0
	if _storm_adv(sim, u, tx, ty, face, run, 2, 0):
		return  # (a shooter: on an attack-move, docs/AI.md 96)
	_go_run(sim, u, tx, ty, face, 6, run)


## The storm's march of unit u to (x, y) on an attack-move (docs/AI.md 96, AP.S_ADV_HOLD): false when u does not
## qualify (the caller gives its plain order): its side's allowance is 0, it is not a shooter with shot left and fire
## at will on, it has spent its allowance of halted ticks (u_shold), the town has an outer wall or West works (wwalls:
## only an open town with no works gives the attack-move), or its anchor is within ADV_ARRIVE of the point. Else true, and the order: none while the sim falls it back
## (BattleAI.skirm_back, or SKM_BACK) or while it holds after its third fall-back (SKM_HELD, as BattleAI._advance);
## none when it is on an attack-move to within STORM_ADV_SAME of (x, y) (the facing not compared: the storm computes it
## afresh at every think, and an order given again makes a halted unit step on and clears the sim's fall-back count);
## else ORDER_ADVANCE with the site's fields (`ground` 1: the street mouth's, as BattleAI._move) and _order key k.
static func _storm_adv(sim, u: int, x: int, y: int, face: int, run: int, k: int, ground: int) -> bool:
	var hold: int = BattleAI.storm_hold(sim, sim.u_side[u])
	if hold <= 0 or sim.u_cls[u] != UT.CLS_MISSILE or sim.u_ammo[u] <= 0 or sim.u_fire[u] == 0 \
			or sim.u_shold[u] >= hold:
		return false
	if sim.n_outer != 0 or int(sim.map_info.get("city", {}).get("wwalls", 0)) != 0:
		return false  # (a town with an outer wall or with works: plain marches, docs/AI.md 96, the measure of 2026-11-27)
	if BattleAI._d(sim.u_ax[u] - x, sim.u_ay[u] - y) <= ADV_ARRIVE:
		return false
	if BattleAI.skirm_back(sim, u) or (sim.u_pmn[u] & BattleAI.SKM_BACK) != 0:
		return true
	if (sim.u_pmn[u] & BattleAI.SKM_HELD) != 0 and sim.tick - sim.u_pmt[u] <= BattleAI.SKIRM_MOVE_WIN:
		return true
	if sim.u_adv[u] != 0 and BattleAI._d(x - sim.u_advx[u], y - sim.u_advy[u]) < STORM_ADV_SAME:
		return true
	var o := {"type": BattleAI.ORDER_ADVANCE, "x": x, "y": y, "facing": face, "width": BattleAI._width(sim, u), "run": run}
	if ground != 0:
		o["ground"] = 1
	BattleAI._order(sim, u, o, k)
	return true


static func _att_missile(sim, u: int, phase: int) -> void:
	var side: int = sim.u_side[u]
	var kn := AP.of(sim, side)
	if sim.u_fighting[u] > 0:
		BattleAI._count(sim, side, AP.C_MISSILE_CAUGHT)
	if sim.u_fire[u] == 0 and sim.u_ammo[u] > 0:
		BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)
	var g: int = sim.ai_gate[side]
	if phase == SP_PURSUE:
		var r := _router(sim, u, kn[AP.S_MIS_ROUTER_R])
		if r >= 0 and sim.u_ammo[u] <= 0:
			if sim.u_order[u] != O_ATTACK or sim.u_target[u] != r:
				BattleAI._attack(sim, u, r, 1)
		return
	if _torch_gate(sim, u, phase, kn):
		return  # (native siege: a melee batter breaks the gate the storm has no ram for; docs/AI.md 45)
	if _gren_siege(sim, u, phase, kn):
		return  # (grenades: Use now at a shut gate or a held building, or up to a gate being hacked; docs/AI.md 39)
	if phase == SP_ASSAULT and sim.u_ammo[u] > 0 and _street_ai(sim, side) and _street_row(sim, u) \
			and sim.t_cover[sim.u_otype[u]] != 0:
		_bound_storm(sim, u)  # (West skirmishers: into the streets by bounds, C7)
		return
	if phase == SP_ASSAULT and (sim.ai_prog[2] != 0 or _no_foot(sim, side) or sim.u_ammo[u] <= 0 \
			or (sim.wt_on != 0 and sim.n_outer == 0 and int(sim.map_info.get("city", {}).get("wwalls", 0)) == 0 \
				and sim.tick - sim.ai_t[side] >= SP_BAND_T)):
		_storm(sim, u)
		return
	BattleAI._set_mode(sim, u, A_COVER)
	if g < 0:
		if sim.n_outer == 0:
			# Open town: stand off the edge facing it.
			var lay: Dictionary = sim.map_info["city"]
			var cx: int = int(lay["cx"]) * M
			var cy: int = int(lay["cy"]) * M
			var rk0 := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_MISSILE)
			var ox: int = sim.u_ax[u]
			var oy: int = sim.u_ay[u]
			var dd := maxi(BattleAI._d(ox - cx, oy - cy), 1)
			var want := int(lay["r0"]) * M * kn[AP.S_OPEN_PCT] / 100 + kn[AP.S_OPEN_OUT]
			if sim.wt_on != 0:
				# A West open town (phase W): a band the field's width across, so
				# off its landward edge, in front of where the unit stands.
				var sgn := 1 if int(lay["top"]) < int(lay["bot"]) else -1
				var edge := int(lay["bot"]) * M
				var ty2 := clampi(edge + sgn * (want - int(lay["r0"]) * M), 8 * M, sim.field_h - 8 * M)
				var tx2 := clampi(ox + _spread(rk0.x, rk0.y, 20 * M), 8 * M, sim.field_w - 8 * M)
				# (A town with no works, walls 0: out of the reach of the defenders it
				# sees shooting from cover, the owner's houses at the street mouths
				# picked the band off; none out of reach on the field: in with the
				# storm. Open-town pass, docs/AI.md 31.)
				var oy2 := _out_of_cover_reach(sim, side, tx2, ty2, sgn) if int(lay.get("wwalls", 0)) == 0 else ty2
				if oy2 == -1:
					_storm(sim, u)
					return
				ty2 = oy2
				if absi(oy - ty2) > 10 * M or sgn * (oy - edge) < 0:
					_go_home(sim, u, tx2, ty2, 256 if sgn < 0 else 768, 10)
				return
			var tx := clampi(cx + (ox - cx) * want / dd + _spread(rk0.x, rk0.y, 20 * M), 8 * M, sim.field_w - 8 * M)
			var ty := clampi(cy + (oy - cy) * want / dd, 8 * M, sim.field_h - 8 * M)
			if dd > want + 10 * M:
				_go_home(sim, u, tx, ty, FM.atan2_a(cy - ty, cx - tx), 10)
		return
	var out: int = kn[AP.S_COVER_OUT]
	if phase == SP_ASSAULT:
		out = kn[AP.S_MIS_BREACH]  # follow up to the breach
	if UT.stat(sim.u_type[u], "m_arc") == 0 and phase == SP_APPROACH:
		out = kn[AP.S_STAGE_OUT]  # javelins wait with the foot
	var rk := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_MISSILE)
	var lat := _spread(rk.x, rk.y, kn[AP.S_MIS_SPREAD])
	var spot := _gate_point(sim, g, out, lat)
	if phase == SP_APPROACH and kn[AP.S_LOB_PCT] > 0 and sim.g_state[g] == GATE_CLOSED:
		var ls := _lob_stand(sim, u, g, spot, lat / 2, kn)
		if ls.x >= 0:
			# (Nothing on the walls before the post in reach: in to lob at the men
			# behind the wall; docs/AI.md 56.)
			if sim.u_order[u] != O_MOVE or BattleAI._d(sim.u_dx[u] - ls.x, sim.u_dy[u] - ls.y) >= 10 * M:
				_go_home(sim, u, ls.x, ls.y, ls.z, 10)
			return
	var face := FM.atan2_a(sim.g_y[g] - spot.y, sim.g_x[g] - spot.x)
	_go_home(sim, u, spot.x, spot.y, face, 10)
	if kn[AP.AK_FIRE_GATE] != 0 and BattleAI._d(spot.x - sim.u_ax[u], spot.y - sim.u_ay[u]) <= 10 * M:
		_fire_at_gate(sim, u, g)


## Covering archer unit u's stand to lob over the wall (docs/AI.md 56,
## AP.S_LOB_PCT): when no enemy on the walls stands within its range of its
## post `post` before the attacked gate g, the nearest enemy on the ground
## behind the wall (from the post; not in a building, seen) is lobbed at from
## S_LOB_PCT % of u's range at it (range_vs, the lob's cut counted), on the
## line from it to the post, `lat` to the side; the stand must be open ground
## the post reaches (outside), out of the gate's lane (LOB_LANE), clear of the
## side's ladders and towers (LOB_EQ_R) and not where the enemy's wall shooters
## reach it with LOB_ODDS times worse odds. (x, y, facing), x = -1 none.
static func _lob_stand(sim, u: int, g: int, post: Vector2i, lat: int, kn: PackedInt32Array) -> Vector3i:
	var none := Vector3i(-1, -1, 0)
	if not sim.lobber(u) or sim.u_ammo[u] <= 0 or sim.u_fighting[u] > 0:
		return none
	var side: int = sim.u_side[u]
	var mr: int = sim.mrange(u)
	var t := -1
	var td := 0
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or BattleAI.is_char(sim, o) or sim.hidden_from(o, side):
			continue
		var d := BattleAI._d(sim.u_cx[o] - post.x, sim.u_cy[o] - post.y)
		if sim.u_wall[o] > 0:
			if d <= mr:
				return none  # (the walk before the post: shoot it from there)
			continue
		if sim.u_lq[o] >= 0 or (sim.occ_on != 0 and sim.u_occ[o] > 0):
			continue
		if t >= 0 and d >= td:
			continue
		if sim.wall_cross_at(post.x, post.y, sim.u_cx[o], sim.u_cy[o]) < 0:
			continue  # (not behind the wall)
		t = o
		td = d
	if t < 0:
		return none
	var rv: int = sim.range_vs(u, t)
	if not sim.lob_over_wall(u, t):
		rv = rv * sim.ARC_OVER_WALL_PCT / 100
	var want: int = rv * kn[AP.S_LOB_PCT] / 100
	if absi(lat) >= want:
		lat = 0
	var tx: int = sim.u_cx[t]
	var ty: int = sim.u_cy[t]
	var dx: int = post.x - tx
	var dy: int = post.y - ty
	var dl: int = maxi(BattleAI._d(dx, dy), 1)
	if dl <= want:
		return none  # (the post is in reach already)
	var al: int = FM.isqrt(want * want - lat * lat)
	var x: int = tx + (dx * al - dy * lat) / dl
	var y: int = ty + (dy * al + dx * lat) / dl
	# Out of the gate's lane: off its axis by LOB_LANE.
	var f: Vector2i = sim.gate_face(g)
	var c := FM.cos_a(sim.g_dir[g])
	var sn := FM.sin_a(sim.g_dir[g])
	var go: int = ((x - f.x) * c + (y - f.y) * sn) / FM.TRIG_ONE
	var gl: int = (-(x - f.x) * sn + (y - f.y) * c) / FM.TRIG_ONE
	if go >= 0 and go <= kn[AP.S_COVER_OUT] and absi(gl) < LOB_LANE:
		var sg := 1 if (gl > 0 or (gl == 0 and lat >= 0)) else -1
		gl = sg * LOB_LANE
		x = f.x + (c * go - sn * gl) / FM.TRIG_ONE
		y = f.y + (sn * go + c * gl) / FM.TRIG_ONE
		if BattleAI._d(x - tx, y - ty) > rv * LOB_MAX_PCT / 100:
			return none
	x = clampi(x, 8 * M, sim.field_w - 8 * M)
	y = clampi(y, 8 * M, sim.field_h - 8 * M)
	var p: Vector2i = sim.open_snap(sim, x, y, sim._ground_mask(u))
	var ra: int = sim.reach_at(post.x, post.y)
	if ra < 0 or sim.reach_at(p.x, p.y) != ra or BattleAI._d(p.x - tx, p.y - ty) > rv * LOB_MAX_PCT / 100:
		return none  # (inside, or no open ground there)
	for q in sim.n_eq:
		if sim.q_side[q] != side or sim.q_state[q] == Q_WRECKED:
			continue
		if (sim.q_kind[q] == EQ_TOWER or sim.q_state[q] == Q_PLANTED) \
				and BattleAI._d(sim.q_x[q] - p.x, sim.q_y[q] - p.y) < LOB_EQ_R:
			return none
	# The enemy's wall shooters reaching the stand against the side's lobbers.
	var thr := 0
	var own := 0
	for o in sim.n_units:
		if sim.u_state[o] != U_READY or sim.u_ammo[o] <= 0 or sim.mrange(o) <= 0:
			continue
		if sim.u_side[o] == side:
			if sim.lobber(o):
				own += sim.u_alive[o]
		elif sim.u_wall[o] > 0 and BattleAI._d(sim.u_cx[o] - p.x, sim.u_cy[o] - p.y) <= sim.range_vs(o, u) + DF_PAD:
			thr += sim.u_alive[o]
	if thr * LOB_ODDS > own:
		return none
	return Vector3i(p.x, p.y, FM.atan2_a(ty - p.y, tx - p.x))


## Attacking missile unit u with a fire kind, standing at its post: it sets
## the attacked gate g alight (docs/AI.md 18, AK_FIRE_GATE) while the gate is
## shut and in reach of its fire missiles and it has some left. True if so.
static func _fire_at_gate(sim, u: int, g: int) -> bool:
	var sk: int = sim.spec_kind(u)
	if sk < 0 or UT.ammo_stat(sk, "fire") <= 0 or g < 0 or sim.g_state[g] != GATE_CLOSED:
		return false
	if sim.u_order[u] != O_NONE or sim.u_fighting[u] > 0 or sim.special_left(u) <= 0:
		return false
	var gf: Vector2i = sim.gate_face(g)
	var rng: int = int(sim.t_m_range[sim.u_type[u]]) * UT.ammo_stat(sk, "range") / 100
	if BattleAI._d(gf.x - sim.u_cx[u], gf.y - sim.u_cy[u]) > rng:
		return false
	if sim.u_akind[u] != 1:
		BattleAI._order(sim, u, {"type": BattleAI.ORDER_AMMO, "on": 1}, 27)
	if sim.u_gtarget[u] != g:
		BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": g, "run": 0}, 0)
	return true


## The West band (an open town's stand-off) at (x, y) moved out (sgn: +1 down the field) of the reach (its range +
## BattleAI.GUN_COVER_PAD) of every defender the side sees shooting from cover (a held building, cover spots); -1 if
## the field ends first.
static func _out_of_cover_reach(sim, side: int, x: int, y: int, sgn: int) -> int:
	var ny := y
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.u_ammo[o] <= 0 or sim.mrange(o) <= 0:
			continue
		if not ((sim.occ_on != 0 and sim.u_occ[o] > 0) or sim.u_cvb[o] >= 0) or sim.hidden_from(o, side):
			continue
		var reach: int = sim.mrange(o) + BattleAI.GUN_COVER_PAD
		var dx: int = x - sim.u_cx[o]
		if absi(dx) >= reach:
			continue
		var cy: int = sim.u_cy[o] + sgn * FM.isqrt(reach * reach - dx * dx)
		if sgn * (cy - ny) > 0:
			ny = cy
	if ny < 8 * M or ny > sim.field_h - 8 * M:
		return -1
	return ny


static func _att_cav(sim, u: int, phase: int) -> void:
	var side: int = sim.u_side[u]
	var kn := AP.of(sim, side)
	if phase == SP_PURSUE:
		var r := _router(sim, u, kn[AP.S_CAV_ROUTER_R])
		if r >= 0:
			if sim.u_order[u] != O_ATTACK or sim.u_target[u] != r:
				BattleAI._attack(sim, u, r, 1)
			return
	# Beasts (a body: elephants) batter the gates of low walls and stay out
	# of the streets (docs/AI.md 19).
	var beast: bool = UT.stat(sim.u_type[u], "body_r") > 0
	if beast and _beast_gate(sim, u, kn):
		return
	if phase == SP_ASSAULT and (sim.ai_prog[2] != 0 or _no_foot(sim, side)) and not (beast and kn[AP.EL_STORM] == 0):
		_storm(sim, u)
		return
	BattleAI._set_mode(sim, u, A_CAVOUT)
	if _engaged(sim, u):
		return
	var t := _nearest_outside(sim, u, kn[AP.S_CAV_OUTSIDE_R])
	if t >= 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != t:
			BattleAI._attack(sim, u, t, 1)
		return
	var g: int = sim.ai_gate[side]
	if g < 0:
		return
	var rk := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_CAV)
	var lat := (kn[AP.S_CAV_WING] + rk.x / 2 * kn[AP.S_CAV_WING_STEP]) * M * (1 if rk.x % 2 == 0 else -1)
	if kn[AP.SK_FEINT] != 0 and phase == SP_APPROACH:
		# The feint: the riders show themselves before another gate.
		var fg := _sk_feint_gate(sim, g)
		if fg >= 0:
			if BattleAI._mem(sim, u, AP.MU_X) == 0:
				BattleAI._mset(sim, u, AP.MU_X, 1)
				BattleAI._count(sim, side, AP.C_SIEGE)
			g = fg
			lat = (rk.x * 2 - (rk.y - 1)) * 15 * M
	var spot := _gate_point(sim, g, kn[AP.S_STAGE_OUT] + kn[AP.S_CAV_BACK], lat)
	var face := FM.atan2_a(sim.g_y[g] - spot.y, sim.g_x[g] - spot.x)
	_go_home(sim, u, spot.x, spot.y, face, 12)


## A beast unit of the attackers goes at the attacked gate while it stands
## shut and its row may batter it (EL_GATE; walls up to its gate_walls).
static func _beast_gate(sim, u: int, kn: PackedInt32Array) -> bool:
	var g: int = sim.ai_gate[sim.u_side[u]]
	if kn[AP.EL_GATE] == 0 or g < 0 or sim.g_state[g] != GATE_CLOSED or not sim.gate_hackable(sim, g) \
			or UT.stat(sim.u_type[u], "gate_walls") < sim.city_walls:
		return false
	BattleAI._set_mode(sim, u, A_HACK)
	if not _engaged(sim, u) and sim.u_gtarget[u] != g:
		BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": g, "run": 0}, 0)
	return true


# ------------------------------------------------------ Skilled (step 3) ---
# Settlement behaviours only a profile with the SK_* knobs runs (docs/AI.md
# 11); memory in BattleSim.ai_mem (BattleAI._mem / _sd).

## Defenders, army level: read which gate is attacked (the one being
## damaged, else one open or broken with attackers near, else the one
## nearest the attackers), shift idle wall units toward it, bring missile
## troops down before it falls, move the reserves' posts up behind it,
## and sally against a weak, isolated party outside a gate.
static func _sk_defend(sim, side: int, kn: PackedInt32Array) -> void:
	var ag := _sk_attacked_gate(sim, side)
	if ag >= 0:
		if kn[AP.S_WALL_SHIFT] != 0 and kn[AP.S_MOUTH] == 0:
			_wall_shift(sim, side, ag)
		if kn[AP.SK_MIS_DOWN_PCT] > 0 and kn[AP.S_MOUTH] == 0:
			_sk_mis_down(sim, side, ag, kn)  # (with the layout they stay up over the stack)
		if kn[AP.SK_BREACH] != 0:
			_sk_breach_posts(sim, side, ag)
	if kn[AP.SK_SALLY_R] > 0:
		_sk_sally(sim, side, kn)


static func _sk_attacked_gate(sim, side: int) -> int:
	var best := -1
	var best_t: int = sim.tick - 300
	for g in sim.n_gates:
		if sim.g_cit[g] != 0:
			continue
		if sim.g_state[g] != GATE_CLOSED and _attackers_near(sim, side, sim.g_x[g], sim.g_y[g], 100 * M) > 0:
			return g
		if sim.g_state[g] == GATE_CLOSED and sim.g_hit_t[g] > best_t:
			best = g
			best_t = sim.g_hit_t[g]
	if best >= 0:
		return best
	# Nobody at a gate yet: the gate nearest the attackers' army.
	var c := _army_centre(sim, 1 - side)
	var bd := 0
	for g in sim.n_gates:
		if sim.g_cit[g] != 0:
			continue
		var d := BattleAI._d(sim.g_x[g] - c.x, sim.g_y[g] - c.y)
		if best < 0 or d < bd:
			best = g
			bd = d
	return best


## Ready attacking units within r of (x, y).
static func _attackers_near(sim, side: int, x: int, y: int, r: int) -> int:
	var n := 0
	for o in sim.n_units:
		if sim.u_side[o] != side and sim.u_state[o] == U_READY \
				and BattleAI._d(sim.u_cx[o] - x, sim.u_cy[o] - y) < r:
			n += 1
	return n


## Wall missile units with nobody in range, on a stretch more than 80 m
## from the attacked gate, move along to the stretch nearest it (at most
## two units a stretch). In transit: u_ai_x = stretch + 1 (_defender).
static func _wall_shift(sim, side: int, ag: int) -> void:
	var gx: int = sim.g_x[ag]
	var gy: int = sim.g_y[ag]
	# Units on (or making for) each stretch, counted once.
	var nseg: int = sim.ws_x0.size()
	var occ := PackedInt32Array()
	occ.resize(nseg)
	occ.fill(0)
	for o in sim.n_units:
		if sim.u_side[o] != side or sim.u_state[o] != U_READY:
			continue
		var on: int = sim.u_wall[o] - 1
		var to: int = sim.u_ai_x[o] - 1 if sim.u_ai[o] == A_WALLU else -1
		if on >= 0 and on < nseg:
			occ[on] += 1
		if to >= 0 and to < nseg and to != on:
			occ[to] += 1
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_ai[u] != A_WALLU:
			continue
		if sim.u_wall[u] == 0 or sim.u_stair[u] != 0 or sim.u_order[u] == O_MOVE or sim.u_ammo[u] <= 0 \
				or sim.u_cls[u] != UT.CLS_MISSILE:
			continue
		var sg0: int = sim.u_wall[u] - 1
		if sim._seg_off(sg0, gx, gy) <= 80 * M or _anyone_in_range(sim, u):
			continue
		if (sim.ws_fl[sg0] & MapGen.SEG_CIT) != 0:
			continue  # (the citadel's wall men stay on it: its gate is shut, a fair siege's acropolis archers marched at it all battle, 2026-10-10)
		var best := -1
		var bd := 0
		var d0: int = sim._seg_off(sg0, gx, gy)
		for sg in nseg:
			if (sim.ws_fl[sg] & MapGen.SEG_CIT) != 0 or sg == sg0 or occ[sg] >= 2 \
					or (sg < sim.ws_state.size() and sim.ws_state[sg] != WS_STANDING) or _battered(sim, sg, AP.of(sim, side)):
				continue
			var d: int = sim._seg_off(sg, gx, gy)
			if d >= d0:
				continue
			if best < 0 or d < bd:
				best = sg
				bd = d
		if best < 0:
			continue
		var p: Vector2i = sim.seg_pt(sim, best, sim.seg_t(sim, best, gx, gy))
		sim.u_ai_x[u] = best + 1
		occ[best] += 1
		BattleAI._order(sim, u, {"type": 1, "x": p.x, "y": p.y, "facing": sim.ws_dir[best],
			"width": BattleAI._width(sim, u), "run": 1}, 2)
		BattleAI._count(sim, side, AP.C_SIEGE)


static func _anyone_in_range(sim, u: int) -> bool:
	for o in sim.n_units:
		if sim.u_side[o] != sim.u_side[u] and sim.u_state[o] == U_READY \
				and sim._reach_dist(u, o, sim.range_vs(u, o)) <= sim.range_vs(u, o):  # (_in_range's measure, 2026-11-30)
			return true
	return false


## Wall missile units within 60 m of the attacked gate come down to the
## street behind it when the gate is below SK_MIS_DOWN_PCT % of its hit
## points (before it falls and the stairs are cut off).
static func _sk_mis_down(sim, side: int, ag: int, kn: PackedInt32Array) -> void:
	if sim.g_state[ag] != GATE_CLOSED or sim.g_hp[ag] * 100 >= sim.g_hp0[ag] * kn[AP.SK_MIS_DOWN_PCT]:
		return
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_ai[u] != A_WALLU:
			continue
		if sim.u_wall[u] == 0 or sim.u_stair[u] != 0 or sim.u_order[u] == O_MOVE or sim.u_cls[u] != UT.CLS_MISSILE:
			continue
		if BattleAI._d(sim.u_cx[u] - sim.g_x[ag], sim.u_cy[u] - sim.g_y[ag]) > 60 * M:
			continue
		var p: Vector2i = sim.wall_inside(sim.u_wall[u] - 1, sim.u_cx[u], sim.u_cy[u])
		BattleAI._order(sim, u, {"type": 1, "x": p.x, "y": p.y, "facing": (sim.g_dir[ag] + 512) & 1023,
			"width": BattleAI._width(sim, u), "run": 1}, 2)
		BattleAI._count(sim, side, AP.C_SIEGE)


## Reserves' posts move up behind the attacked gate once it is below half
## its hit points (or open / broken), so they counter-charge the breach
## (MU_X 20: moved).
static func _sk_breach_posts(sim, side: int, ag: int) -> void:
	if sim.g_state[ag] == GATE_CLOSED and sim.g_hp[ag] * 2 >= sim.g_hp0[ag]:
		return
	var dir: int = sim.g_dir[ag]
	var k := 0
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_ai[u] != A_RESERVE:
			continue
		if sim.u_cls[u] == UT.CLS_MISSILE or sim.u_cls[u] == UT.CLS_ART or BattleAI._mem(sim, u, AP.MU_X) == 20:
			continue
		var hx: int = sim.u_ai_x[u]
		var hy: int = sim.u_ai_y[u]
		if BattleAI._d(hx - sim.g_ix[ag], hy - sim.g_iy[ag]) < 60 * M:
			continue
		var back := (25 + 12 * (k / 2)) * M
		var lat := (8 * M) * (1 if k % 2 == 0 else -1)
		var c := FM.cos_a(dir)
		var sn := FM.sin_a(dir)
		var px: int = sim.g_ix[ag] - (c * back + sn * lat) / FM.TRIG_ONE
		var py: int = sim.g_iy[ag] - (sn * back - c * lat) / FM.TRIG_ONE
		if (sim.veg_bits(px, py) & MapGen.V_URBAN) == 0 or sim.obs_kind(px, py) != MapGen.C_OPEN:
			continue
		sim.u_ai_x[u] = px
		sim.u_ai_y[u] = py
		BattleAI._mset(sim, u, AP.MU_X, 20)
		BattleAI._count(sim, side, AP.C_SIEGE)
		k += 1


## Sally: a closed gate with a weak party of attackers within SK_SALLY_R
## outside it and no other attackers within 2.5 times that: if the foot
## and riders within 60 m inside it are 1.5 times as strong, the gate opens
## and they go out at them (MU_X 30), back in after 45 s or when nobody is
## left near; the gate is shut again by the usual rule once they are in.
static func _sk_sally(sim, side: int, kn: PackedInt32Array) -> void:
	var r := kn[AP.SK_SALLY_R]
	var cur := BattleAI._sd(sim, side, AP.SD_SALLY) - 1
	if cur >= 0:
		if sim.tick - BattleAI._sd(sim, side, AP.SD_SALLY_T) > 450 \
				or _attackers_near(sim, side, sim.g_ox[cur], sim.g_oy[cur], 2 * r) == 0 or sim.g_state[cur] == GATE_BROKEN:
			BattleAI._sdset(sim, side, AP.SD_SALLY, 0)
			for u in sim.n_units:
				if sim.u_side[u] == side and BattleAI._mem(sim, u, AP.MU_X) == 30:
					BattleAI._mset(sim, u, AP.MU_X, 0)
		return
	for g in sim.n_gates:
		if sim.g_cit[g] != 0 or sim.g_state[g] != GATE_CLOSED:
			continue
		var ox: int = sim.g_ox[g]
		var oy: int = sim.g_oy[g]
		var near := _attackers_near(sim, side, ox, oy, r)
		if near == 0 or _attackers_near(sim, side, ox, oy, r * 5 / 2) != near:
			continue
		var att := 0
		for o in sim.n_units:
			if sim.u_side[o] != side and sim.u_state[o] == U_READY and BattleAI._d(sim.u_cx[o] - ox, sim.u_cy[o] - oy) < r \
					and not BattleAI.is_char(sim, o):
				att += sim.u_alive[o] * UT.stat(sim.u_type[o], "cost")
		var dfn := 0
		var party: Array = []
		for u in sim.n_units:
			if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_wall[u] != 0:
				continue
			var c: int = sim.u_cls[u]
			if c == UT.CLS_MISSILE or c == UT.CLS_ART or sim.u_ai[u] == A_CIT or BattleAI.is_char(sim, u):
				continue
			if BattleAI._d(sim.u_cx[u] - sim.g_ix[g], sim.u_cy[u] - sim.g_iy[g]) < 60 * M:
				dfn += sim.u_alive[u] * UT.stat(sim.u_type[u], "cost")
				party.append(u)
		if party.is_empty() or dfn * 100 < att * 150:
			continue
		sim.queue_order({"tick": sim.tick, "type": ORDER_GATE, "unit": party[0], "gate": g, "on": 0,
			"player": BattleAI.AI_PLAYER_BASE + side, "seq": 8000 + g})
		for u in party:
			BattleAI._mset(sim, u, AP.MU_X, 30)
		BattleAI._sdset(sim, side, AP.SD_SALLY, g + 1)
		BattleAI._sdset(sim, side, AP.SD_SALLY_T, sim.tick)
		BattleAI._count(sim, side, AP.C_SIEGE)
		return


## Defender unit think, Skilled parts first: a sallying unit goes at the
## nearest attacker outside its gate; a wall unit in transit to another
## stretch keeps going. Returns true when it handled the unit.
static func _sk_defender(sim, u: int, kn: PackedInt32Array) -> bool:
	var x := BattleAI._mem(sim, u, AP.MU_X)
	if x == 30:
		var g := BattleAI._sd(sim, sim.u_side[u], AP.SD_SALLY) - 1
		if g < 0:
			BattleAI._mset(sim, u, AP.MU_X, 0)
			return false
		if _engaged(sim, u):
			return true
		var t := _nearest_attacker(sim, u, sim.g_ox[g], sim.g_oy[g], 2 * kn[AP.SK_SALLY_R], false)
		if t >= 0:
			if sim.u_order[u] != O_ATTACK or sim.u_target[u] != t:
				BattleAI._attack(sim, u, t, 1)
			return true
		return false
	return false


## Attacking batteries in their first SK_WALL_ART ticks at the gate shoot
## the wall units over it (within 60 m of it and in reach), if any.
static func _sk_wall_target(sim, u: int, g: int, kn: PackedInt32Array) -> bool:
	var side: int = sim.u_side[u]
	if sim.tick - sim.ai_t[side] > kn[AP.SK_WALL_ART] + 2 * kn[AP.S_HACK_AFTER] / 3:
		return false
	var ty: int = sim.u_type[u]
	var rng := int(sim.t_m_range[ty])
	var mn := UT.stat(ty, "m_min")
	var best := -1
	var bd := 0
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.u_wall[o] == 0:
			continue
		var d := BattleAI._d(sim.u_cx[o] - sim.g_x[g], sim.u_cy[o] - sim.g_y[g])
		if d > 60 * M or not sim._art_in_range(u, o, mn, rng):
			continue
		if best < 0 or d < bd:
			best = o
			bd = d
	if best < 0:
		return false
	if sim.u_order[u] != O_ATTACK or sim.u_target[u] != best:
		BattleAI._attack(sim, u, best, 0)
	return true


## Storming foot outside the walls wait before the breach while three or
## more of ours are already crowding the street just inside it.
static func _sk_storm_wait(sim, u: int, _kn: PackedInt32Array) -> bool:
	var g: int = sim.ai_gate[sim.u_side[u]]
	if g < 0 or (sim.veg_bits(sim.u_cx[u], sim.u_cy[u]) & MapGen.V_URBAN) != 0:
		return false
	var crowd := 0
	for o in sim.n_units:
		if o != u and sim.u_side[o] == sim.u_side[u] and sim.u_state[o] == U_READY \
				and BattleAI._d(sim.u_cx[o] - sim.g_ix[g], sim.u_cy[o] - sim.g_iy[g]) < 25 * M:
			crowd += 1
	if crowd < 3:
		return false
	var spot := _gate_point(sim, g, 30 * M, _spread(_rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_INF \
		or sim.u_cls[o] == UT.CLS_PIKE).x % 3, 3, 20 * M))
	_go_home(sim, u, spot.x, spot.y, FM.atan2_a(sim.g_y[g] - spot.y, sim.g_x[g] - spot.x), 8)
	return true


## The other closed outer gate nearest gate g (the feint's), or -1.
static func _sk_feint_gate(sim, g: int) -> int:
	var best := -1
	var bd := 0
	for k in sim.n_gates:
		if k == g or sim.g_cit[k] != 0 or sim.g_state[k] != GATE_CLOSED:
			continue
		var d := BattleAI._d(sim.g_x[k] - sim.g_x[g], sim.g_y[k] - sim.g_y[g])
		if best < 0 or d < bd:
			best = k
			bd = d
	return best


## Nearest routing enemy within r that can be reached (not on a wall).
static func _router(sim, u: int, within: int) -> int:
	var best := -1
	var best_d := within * within
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_ROUTING or sim.u_wall[o] > 0:
			continue
		var d := BattleAI._dist2(sim, u, o)
		if d < best_d:
			best = o
			best_d = d
	return best


# ------------------------------------------------ siege equipment, towers ---
# docs/AI.md 13. Runs only in battles with siege equipment or tower engines
# (sim.sg_on), so the others play exactly as before.

## A ram of the side that can still work a gate (on the ground or carried
## by one of ours), -1 none.
static func _ram_avail(sim, side: int) -> int:
	for q in sim.n_eq:
		if sim.q_kind[q] != EQ_RAM or sim.q_side[q] != side:
			continue
		if sim.q_state[q] == Q_GROUND or sim.q_state[q] == Q_CARRIED:
			return q
	return -1


## The gate a ram should go at now, -1 none: in the approach the gate the
## army goes for (while shut); in the assault the citadel's gate while it
## is shut against us.
static func _ram_target(sim, side: int, phase: int) -> int:
	if phase == SP_APPROACH:
		var g: int = sim.ai_gate[side]
		return g if g >= 0 and sim.g_state[g] == GATE_CLOSED else -1
	if phase == SP_ASSAULT:
		var cg: int = sim.cit_gate
		if sim.fort_on != 0 and sim.ai_fort[side] != 2:
			return -1  # (taking the town round the fort: no ram at it)
		return cg if cg >= 0 and sim.g_state[cg] == GATE_CLOSED else -1
	return -1


## Attacking foot unit u may be given a piece of equipment: ready, on the
## ground (not on a wall or a ladder move), not already given one, not
## falling back, not fighting, on the piece's own ground.
static func _equip_free(sim, u: int, side: int, q: int) -> bool:
	if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_wall[u] > 0 or sim.u_stair[u] != 0:
		return false
	var m: int = sim.u_ai[u]
	if m == A_LADDER or m == A_RAM or m == A_MANTLET or m == BattleAI.A_RETIRE or sim.u_carry[u] >= 0 \
			or BattleAI.is_wagon(sim, u) or BattleAI.is_char(sim, u):
		return false
	if sim.u_fighting[u] > 0:
		return false
	var ra: int = sim.reach_at(sim.u_ax[u], sim.u_ay[u])
	return ra >= 0 and ra == sim.reach_at(sim.q_x[q], sim.q_y[q])


## The unit of ours holding piece q: carrying it, or given it (u_ai_x =
## q + 1 in mode A_RAM / A_LADDER); -1 none.
static func _holder(sim, side: int, q: int) -> int:
	if sim.q_state[q] == Q_CARRIED:
		var c: int = sim.q_unit[q]
		if c >= 0 and sim.u_side[c] == side:
			return c
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY \
				and (sim.u_ai[u] == A_RAM or sim.u_ai[u] == A_LADDER or sim.u_ai[u] == A_MANTLET) and sim.u_ai_x[u] == q + 1:
			return u
	return -1


## Attackers, army level (docs/AI.md 15): who carries what. The ram goes to
## the foot unit least wanted in the streets (pikes, then light, spears,
## heavy; nearest first) while there is a shut gate for it; up to
## S_LADDER_UNITS ladder sets to the heaviest infantry (heavy, light,
## spears) while ladders are wanted; each planted set gets up to
## S_LADDER_FOLLOW more infantry climbing it. A unit keeps its piece
## (A_RAM / A_LADDER, u_ai_x = piece + 1) until it has no more use for it.
static func _assign_equip(sim, side: int, phase: int, kn: PackedInt32Array) -> void:
	var g: int = sim.ai_gate[side]
	# The ram.
	var rq := _ram_avail(sim, side)
	if rq >= 0 and _ram_target(sim, side, phase) >= 0:
		var h := _holder(sim, side, rq)
		if h >= 0:
			if sim.u_ai[h] != A_RAM:
				BattleAI._set_mode(sim, h, A_RAM)
				sim.u_ai_x[h] = rq + 1
		else:
			var best := -1
			var bk := 0
			for u in sim.n_units:
				var c: int = sim.u_cls[u]
				if (c != UT.CLS_INF and c != UT.CLS_PIKE) or not _equip_free(sim, u, side, rq):
					continue
				var key := _foot_key(sim, u)
				var rk := (3 - key) if c != UT.CLS_PIKE else -1
				var k: int = (rk + 1) * 100000 + BattleAI._d(sim.u_cx[u] - sim.q_x[rq], sim.u_cy[u] - sim.q_y[rq]) / M
				if best < 0 or k < bk:
					best = u
					bk = k
			if best >= 0:
				BattleAI._set_mode(sim, best, A_RAM)
				sim.u_ai_x[best] = rq + 1
				BattleAI._count(sim, side, AP.C_SIEGE)
	var fstorm: bool = sim.fort_on != 0 and sim.ai_fort[side] == 2 and phase == SP_ASSAULT
	if fstorm:
		g = sim.cit_gate  # (storming the fort: its walls and gate)
	elif phase != SP_APPROACH or g < 0:
		return
	_assign_mantlets(sim, side, g)
	# Siege towers (walls 2-3): each of ours on the ground goes at once (it
	# is slow) to the free infantry unit with the most men (S_TOWER_CREW;
	# Easy: the nearest, which may be too few to push it well); a planted
	# one gets S_TOWER_FOLLOW more infantry crossing it.
	if sim.city_walls >= TOWER_WALLS:
		for q in sim.n_eq:
			if sim.q_kind[q] != EQ_TOWER or sim.q_side[q] != side:
				continue
			if sim.q_state[q] == Q_PLANTED:
				_follow(sim, side, q, kn[AP.S_TOWER_FOLLOW])
				continue
			if sim.q_state[q] != Q_GROUND and sim.q_state[q] != Q_CARRIED:
				continue
			if _holder(sim, side, q) >= 0:
				continue
			var best := -1
			var bk := 0
			for u in sim.n_units:
				if sim.u_cls[u] != UT.CLS_INF or not _equip_free(sim, u, side, q):
					continue
				var k: int = BattleAI._d(sim.u_cx[u] - sim.q_x[q], sim.u_cy[u] - sim.q_y[q]) / M
				if kn[AP.S_TOWER_CREW] != 0:
					k = (10000 - sim.u_alive[u]) * 10 + _foot_key(sim, u)
				k = k * 1000 + u
				if best < 0 or k < bk:
					best = u
					bk = k
			if best >= 0:
				BattleAI._set_mode(sim, best, A_LADDER)
				sim.u_ai_x[best] = q + 1
				BattleAI._count(sim, side, AP.C_SIEGE)
	if sim.city_walls < kn[AP.S_LADDER_WALLS] and _art_ready(sim, side):
		return  # the engines will have the gate down before the ladders are up
	# Ladder parties: the sets on the ground or carried, heaviest infantry
	# first (sets already planted count: S_LADDER_UNITS sets in all).
	var parties := 0
	for q0 in sim.n_eq:
		if _ladderish(sim.q_kind[q0]) and sim.q_side[q0] == side and sim.q_state[q0] == Q_PLANTED:
			parties += 1
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_ai[u] == A_LADDER and sim.u_ai_x[u] > 0:
			var q0: int = sim.u_ai_x[u] - 1
			if sim.q_state[q0] != Q_PLANTED and _ladderish(sim.q_kind[q0]):
				parties += 1
	for q in sim.n_eq:
		if not _ladderish(sim.q_kind[q]) or sim.q_side[q] != side:
			continue
		if sim.q_state[q] == Q_PLANTED:
			_follow(sim, side, q, kn[AP.S_LADDER_FOLLOW])  # more infantry up the planted set
			continue
		if sim.q_state[q] != Q_GROUND and sim.q_state[q] != Q_CARRIED:
			continue
		if _holder(sim, side, q) >= 0 or parties >= kn[AP.S_LADDER_UNITS]:
			continue
		var best := -1
		var bk := 0
		for u in sim.n_units:
			if sim.u_cls[u] != UT.CLS_INF or not _equip_free(sim, u, side, q):
				continue
			var k: int = _foot_key(sim, u) * 1000 + u
			if best < 0 or k < bk:
				best = u
				bk = k
		if best < 0:
			break
		BattleAI._set_mode(sim, best, A_LADDER)
		sim.u_ai_x[best] = q + 1
		parties += 1
		BattleAI._count(sim, side, AP.C_SIEGE)


## A ladder kind: ladders or the natives' scaling poles (docs/AI.md 45: poles are taken up as ladders).
static func _ladderish(k: int) -> bool:
	return k == EQ_LADDERS or k == EQ_POLES


## Followers for planted piece q (ladders, a siege tower): while fewer than
## 1 + n units of ours are on it, the nearest waiting infantry is sent up.
static func _follow(sim, side: int, q: int, n: int) -> void:
	var on := 0
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_ai[u] == A_LADDER \
				and sim.u_ai_x[u] == q + 1:
			on += 1
	if on >= 1 + n:
		return
	var fb := -1
	var fd := 0
	for u in sim.n_units:
		var fm: int = sim.u_ai[u]
		if sim.u_cls[u] != UT.CLS_INF or not _equip_free(sim, u, side, q):
			continue
		if fm != A_WAIT and not (sim.fort_on != 0 and fm == A_STORM and not _engaged(sim, u) \
				and BattleAI._d(sim.u_cx[u] - sim.q_x[q], sim.u_cy[u] - sim.q_y[q]) < FORT_FOLLOW_R):
			continue
		var d := BattleAI._d(sim.u_cx[u] - sim.q_x[q], sim.u_cy[u] - sim.q_y[q])
		if fb < 0 or d < fd:
			fb = u
			fd = d
	if fb >= 0:
		BattleAI._set_mode(sim, fb, A_LADDER)
		sim.u_ai_x[fb] = q + 1
		BattleAI._count(sim, side, AP.C_SIEGE)


## A unit gives up its piece of equipment (puts it down if it carries it)
## and goes back to the foot's usual work.
static func _release(sim, u: int) -> void:
	if sim.u_carry[u] >= 0:
		BattleAI._order(sim, u, {"type": ORDER_DROP}, 24)
	BattleAI._set_mode(sim, u, A_WAIT)


## The ram's unit (A_RAM, u_ai_x = the ram + 1): to the ram and picks it up;
## carrying it, at the gate it goes for (_ram_target; Skilled first waits,
## out of the towers' reach, for the towers by the gate to be silenced, at
## most S_RAM_WAIT into the approach) and batters it. The sim puts the ram
## down once the gate breaks; with no shut gate left for it the unit puts it
## down and fights as the others. Returns true while it handled the unit.
static func _att_ram(sim, u: int, phase: int) -> bool:
	var side: int = sim.u_side[u]
	var kn := AP.of(sim, side)
	var q: int = sim.u_ai_x[u] - 1
	var g := _ram_target(sim, side, phase)
	if q < 0 or q >= sim.n_eq or sim.q_kind[q] != EQ_RAM or g < 0 \
			or (sim.q_state[q] != Q_GROUND and not (sim.q_state[q] == Q_CARRIED and sim.q_unit[q] == u)):
		_release(sim, u)
		return false
	if sim.q_state[q] == Q_GROUND:
		if sim.u_carry[u] >= 0:
			BattleAI._order(sim, u, {"type": ORDER_DROP}, 24)
			return true
		if _engaged(sim, u):
			return true
		if sim.u_pick[u] != q:
			var far := BattleAI._d(sim.u_cx[u] - sim.q_x[q], sim.u_cy[u] - sim.q_y[q]) > 40 * M
			BattleAI._order(sim, u, {"type": ORDER_PICKUP, "equip": q, "run": 1 if far else 0}, 25)
		return true
	# Carrying it.
	if phase == SP_APPROACH and kn[AP.S_RAM_WAIT] > 0 and sim.tick - sim.ai_t[side] < kn[AP.S_RAM_WAIT] \
			and _tower_near_gate(sim, -1, g, 40 * M, false) >= 0:
		var spot := _gate_point(sim, g, kn[AP.S_STAGE_OUT], 0)
		_go_home(sim, u, spot.x, spot.y, FM.atan2_a(sim.g_y[g] - spot.y, sim.g_x[g] - spot.x), 10)
		return true
	if sim.u_gtarget[u] != g:
		BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": g, "run": 0}, 0)
		BattleAI._count(sim, side, AP.C_SIEGE)
	return true


## An enemy tower engine still working (crew, engine, shots) within r of
## gate g's face, nearest it first; with battery u (>= 0, `reach`) only one
## it can shoot from where it stands. -1 none.
static func _tower_near_gate(sim, u: int, g: int, r: int, reach: bool) -> int:
	var f: Vector2i = sim.gate_face(g)
	var side: int = sim.u_side[u] if u >= 0 else 1 - sim.city_def
	var best := -1
	var bd := r
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or not sim.is_tower(o) or sim.u_ammo[o] <= 0:
			continue
		var d := BattleAI._d(sim.u_ax[o] - f.x, sim.u_ay[o] - f.y)
		if d >= bd:
			continue
		if reach:
			var ty: int = sim.u_type[u]
			if not sim._art_in_range(u, o, UT.stat(ty, "m_min"), int(sim.t_m_range[ty])):
				continue
			if UT.stat(ty, "m_kind") == 1 and not sim.lof_units(u, o):
				continue
		best = o
		bd = d
	return best


## Time for the ladders: S_LADDER_AFTER into the approach, or sooner once
## gate g is under attack (below 85 % of its hit points), so the defenders
## have two places to hold at once.
static func _ladder_time(sim, side: int, g: int, kn: PackedInt32Array) -> bool:
	if sim.tick - sim.ai_t[side] >= kn[AP.S_LADDER_AFTER]:
		return true
	return sim.g_hp[g] * 100 < sim.g_hp0[g] * 85


static func _foot_key(sim, u: int) -> int:
	var ty: int = sim.u_type[u]
	var b := UT.base_of(ty)
	if b == UT.HEAVY:
		return 0
	if b == UT.LIGHT:
		return 1
	if b == UT.SPEAR:
		return 2
	if ty >= UT.ROME_N and UT.line_of(ty) == "heavy":
		return 0  # (native siege, docs/AI.md 45: the West's heavy line, the Holcan, rodeleros, cutlass men, first up the ladders)
	return 3


## A ladder unit (A_LADDER, u_ai_x = its set + 1): on the ground outside, to
## its set and picks it up; carrying it, waits with the foot until ladder
## time, then plants it on the weakest stretch near gate g (_ladder_spot)
## and climbs; a follower climbs the set where it is planted. Once over,
## down into the town to the inside of the nearest closed outer gate (it
## unbars it); inside with no closed gate left, it storms.
static func _escalade(sim, u: int, g: int, kn: PackedInt32Array) -> void:
	var st: int = sim.u_stair[u]
	if st == ST_LADDER or st == ST_LADDER_GO:
		return
	if _engaged(sim, u):
		return
	var inside: bool = sim.u_wall[u] > 0 or st == 1
	var fortw: bool = sim.fort_on != 0
	if not inside and fortw and sim.in_fort(u):
		inside = true  # (over the fort's wall: on its parade)
	if not inside and sim.u_lq[u] >= 0 and not fortw:
		var ra: int = sim.reach_at(sim.u_ax[u], sim.u_ay[u])
		for k in sim.n_gates:
			if sim.g_cit[k] == 0 and ra >= 0 and sim.reach_at(sim.g_ix[k], sim.g_iy[k]) == ra:
				inside = true
				break
	if inside:
		var tg := -1
		var bd := 0
		for k in sim.n_gates:
			if (sim.g_cit[k] != 0) != fortw or sim.g_state[k] != GATE_CLOSED:
				continue
			var d := BattleAI._d(sim.g_ix[k] - sim.u_cx[u], sim.g_iy[k] - sim.u_cy[u])
			if tg < 0 or d < bd:
				tg = k
				bd = d
		if tg < 0:
			_storm(sim, u)
			return
		if sim.u_gtarget[u] != tg:
			BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": tg, "run": 1}, 0)
		return
	var q: int = sim.u_ai_x[u] - 1
	if q < 0 or q >= sim.n_eq or (not _ladderish(sim.q_kind[q]) and sim.q_kind[q] != EQ_TOWER) \
			or sim.q_state[q] == Q_WRECKED or (sim.q_state[q] == Q_CARRIED and sim.q_unit[q] != u) \
			or sim.q_side[q] != sim.u_side[u]:
		_release(sim, u)
		return
	if sim.q_state[q] == Q_GROUND:
		if sim.u_carry[u] >= 0:
			BattleAI._order(sim, u, {"type": ORDER_DROP}, 24)
			return
		if sim.u_pick[u] != q:
			var far := BattleAI._d(sim.u_cx[u] - sim.q_x[q], sim.u_cy[u] - sim.q_y[q]) > 40 * M
			BattleAI._order(sim, u, {"type": ORDER_PICKUP, "equip": q, "run": 1 if far else 0}, 25)
		return
	var p := Vector3i(sim.q_wx[q], sim.q_wy[q], sim.q_seg[q])
	if sim.q_state[q] == Q_CARRIED:
		if sim.q_kind[q] != EQ_TOWER and not _ladder_time(sim, sim.u_side[u], g, kn):
			# Ladders ready: wait with the foot.
			var rk := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_INF or sim.u_cls[o] == UT.CLS_PIKE)
			var spot := _gate_point(sim, g, kn[AP.S_STAGE_OUT], _spread(rk.x, rk.y, kn[AP.S_FOOT_SPREAD]))
			_go_home(sim, u, spot.x, spot.y, FM.atan2_a(sim.g_y[g] - spot.y, sim.g_x[g] - spot.x), 10)
			return
		p = _ladder_spot(sim, u, g, kn)
		if p.z < 0:
			return
	if sim.u_order[u] == O_MOVE and BattleAI._d(sim.u_dx[u] - p.x, sim.u_dy[u] - p.y) < 4 * M:
		return
	var far2 := BattleAI._d(sim.u_cx[u] - p.x, sim.u_cy[u] - p.y) > 60 * M
	BattleAI._order(sim, u, {"type": 1, "x": p.x, "y": p.y, "facing": sim.ws_dir[p.z],
		"width": BattleAI._width(sim, u), "run": 1 if far2 and sim.u_carry[u] < 0 else 0}, 2)
	BattleAI._count(sim, sim.u_side[u], AP.C_SIEGE)


## Where ladder unit u plants its set: the middle of a land-wall stretch
## within 140 m of gate g with a foot it can reach, scored by metres from
## the gate and from the unit plus S_LADDER_DEF_W per defending man on the walls within 40 m
## of it and 60 per working tower within 60 m, a stretch another of ours is
## on, bound for or has ladders planted on 200 m more. (x, y, stretch);
## stretch -1 none.
static func _ladder_spot(sim, u: int, g: int, kn: PackedInt32Array) -> Vector3i:
	var best := Vector3i(0, 0, -1)
	var best_s := 0
	var side: int = sim.u_side[u]
	for sg in sim.ws_x0.size():
		if (sim.ws_fl[sg] & (MapGen.SEG_SEA | MapGen.SEG_CIT)) != 0:
			continue
		var p: Vector2i = sim.seg_pt(sim, sg, sim.seg_len(sim, sg) / 2)
		var dg := BattleAI._d(p.x - sim.g_x[g], p.y - sim.g_y[g])
		if dg > 140 * M:
			continue
		# (Carrying ladders is slow: the walk there counts as much again.)
		var sc := dg / M + BattleAI._d(p.x - sim.u_cx[u], p.y - sim.u_cy[u]) / M
		for o in sim.n_units:
			if sim.u_state[o] != U_READY or o == u:
				continue
			if sim.u_side[o] != side:
				if sim.u_wall[o] == 0:
					continue
				var dd := BattleAI._d(sim.u_cx[o] - p.x, sim.u_cy[o] - p.y)
				if sim.is_tower(o):
					if dd < 60 * M and sim.u_ammo[o] > 0:
						sc += 60 * kn[AP.S_LADDER_DEF_W]
				elif dd < 40 * M:
					sc += sim.u_alive[o] * kn[AP.S_LADDER_DEF_W]
			elif sim.u_wall[o] == sg + 1 or ((sim.u_stair[o] == ST_LADDER_GO or sim.u_stair[o] == ST_LADDER) \
					and sim.u_sseg[o] == sg):
				sc += 200
		for q in sim.n_eq:
			if sim.q_state[q] == Q_PLANTED and sim.q_seg[q] == sg:
				sc += 200
		if best.z >= 0 and sc >= best_s:
			continue
		if not sim.ladder_ok(sim, u, sg, p.x, p.y):
			continue
		best = Vector3i(p.x, p.y, sg)
		best_s = sc
	return best


## A tower's engine (defenders): with S_TOWER_FOCUS it picks, in reach and
## safe to shoot, the ram or a siege tower's crew, then batteries, then men at a gate's face, on a
## ladder or up on the wall (nearest first in each class); else it fires at
## will.
static func _tower(sim, u: int) -> void:
	BattleAI._set_mode(sim, u, A_TOWER)
	var kn := AP.of(sim, sim.u_side[u])
	if sim.u_fire[u] == 0:
		BattleAI._order(sim, u, {"type": ORDER_FIRE, "on": 1}, 21)
	if kn[AP.S_TOWER_FOCUS] == 0 or sim.u_ammo[u] <= 0:
		return
	var ty: int = sim.u_type[u]
	var mn := UT.stat(ty, "m_min")
	var rng := int(sim.t_m_range[ty])
	var best := -1
	var best_s := 0
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY or sim.u_alive[o] <= 0 \
				or sim.hidden_from(o, sim.u_side[u]):
			continue
		var cls := 0
		var ck: int = sim.carrying(sim, o)
		if ck == EQ_RAM or ck == EQ_TOWER or (sim.ch_on != 0 and sim.u_char[o] >= UT.CK_FOOT and sim.u_char[o] <= UT.CK_SIEGE):
			cls = 3  # (a hero in reach: as the ram's crew)
		elif sim.u_cls[o] == UT.CLS_ART:
			cls = 2
		elif sim.u_wall[o] > 0 or sim.u_stair[o] == ST_LADDER:
			cls = 1
		else:
			for k in sim.n_gates:
				if sim.g_state[k] == GATE_CLOSED and sim.g_cit[k] == 0 \
						and BattleAI._d(sim.u_cx[o] - sim.g_ox[k], sim.u_cy[o] - sim.g_oy[k]) < 25 * M:
					cls = 1
					break
		if cls == 0:
			continue
		var sc := cls * 100000 - BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u]) / M
		if best >= 0 and sc <= best_s:
			continue
		if not sim._art_in_range(u, o, mn, rng) or not sim.art_safe(u, o):
			continue
		best = o
		best_s = sc
	if best >= 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != best:
			BattleAI._attack(sim, u, best, 0)
	elif sim.u_order[u] == O_ATTACK:
		BattleAI._order(sim, u, {"type": 3}, 22)  # halt: fire at will


## Defenders, army level: each attacking unit climbing or up on the wall
## without a defender sent against it gets the nearest reserve foot unit
## (infantry that may man the walls), sent up onto its stretch.
static func _esc_reply(sim, side: int) -> void:
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY:
			continue
		if sim.u_stair[o] != ST_LADDER and sim.u_wall[o] == 0:
			continue
		var taken := false
		for d in sim.n_units:
			if sim.u_side[d] == side and sim.u_state[d] == U_READY and sim.u_ai[d] == A_ESC and sim.u_ai_y[d] == o:
				taken = true
				break
		if taken:
			continue
		var best := -1
		var bd := 0
		for d in sim.n_units:
			if sim.u_side[d] != side or sim.u_state[d] != U_READY:
				continue
			var dm: int = sim.u_ai[d]
			if sim.fort_on != 0:
				if dm != A_CIT:
					continue  # (a West fort: its garrison, not the town's defenders outside its shut gate)
			elif dm != A_RESERVE and dm != A_PLAZA and not (dm == A_MOUTH and sim.u_ai_y[d] >= 2):
				continue  # (the stack's front and the unit behind it stay)
			if sim.u_cls[d] != UT.CLS_INF or not sim.can_man_walls(sim, d) or sim.u_wall[d] > 0 or _engaged(sim, d):
				continue
			var dd := BattleAI._d(sim.u_cx[d] - sim.u_cx[o], sim.u_cy[d] - sim.u_cy[o])
			if best < 0 or dd < bd:
				best = d
				bd = dd
		if best < 0:
			return
		BattleAI._set_mode(sim, best, A_ESC)
		sim.u_ai_y[best] = o
		_esc_send(sim, best, o)
		BattleAI._count(sim, side, AP.C_SIEGE)


## Send defender u up onto the stretch attacking unit o climbs or holds, at
## the point nearest o's men.
static func _esc_send(sim, u: int, o: int) -> void:
	var sg: int = sim.u_wall[o] - 1
	if sg < 0:
		return
	var p: Vector2i = sim.seg_pt(sim, sg, sim.seg_t(sim, sg, sim.u_cx[o], sim.u_cy[o]))
	BattleAI._order(sim, u, {"type": 1, "x": p.x, "y": p.y, "facing": sim.ws_dir[sg],
		"width": BattleAI._width(sim, u), "run": 1}, 2)


## A defender sent against ladder men: up and fighting while they are on the
## wall (following them to another stretch); once they are gone (dead, down
## into the town, back down the ladders) it comes down and holds the foot of
## the stair as a reserve.
static func _esc_unit(sim, u: int) -> void:
	var o: int = sim.u_ai_y[u]
	var on: bool = o >= 0 and o < sim.n_units and sim.u_state[o] == U_READY \
		and (sim.u_wall[o] > 0 or sim.u_stair[o] == ST_LADDER)
	if not on:
		var sg: int = sim.u_wall[u] - 1
		BattleAI._set_mode(sim, u, A_RESERVE)
		if sg >= 0 and sim.u_stair[u] == 0:
			var p: Vector2i = sim.wall_inside(sg, sim.u_cx[u], sim.u_cy[u])
			sim.u_ai_x[u] = p.x
			sim.u_ai_y[u] = p.y
		else:
			sim.u_ai_x[u] = sim.u_ax[u]
			sim.u_ai_y[u] = sim.u_ay[u]
		return
	if sim.u_stair[u] != 0 or sim.u_order[u] == O_MOVE:
		return  # on its way up
	if sim.u_wall[u] != sim.u_wall[o]:
		_esc_send(sim, u, o)


# --------------------------------------------------------------- mantlets ---
# docs/AI.md 23. The attackers carry their mantlets (BattleSim EQ_MANTLET,
# screens against missiles) to a screen line before the heavy batteries
# (where the stone and bolt throwers set up; none: MANTLET_OUT from the
# attacked gate) in the approach, set them down facing the wall and go back
# to their plan. One plan, every level; the defenders ignore mantlets.

## Mantlet q's rank among side's mantlets (any state, index order) and how
## many there are: Vector2i(rank, count).
static func _mantlet_rank(sim, side: int, q: int) -> Vector2i:
	var k := 0
	var n := 0
	for o in sim.n_eq:
		if sim.q_kind[o] != EQ_MANTLET or sim.q_side[o] != side:
			continue
		if o < q:
			k += 1
		n += 1
	return Vector2i(k, n)


## Where the side's mantlet of rank k (of n) stands against gate g,
## MANTLET_BEFORE toward the gate from the front of the unit it screens:
## one a missile unit at its post on its shooting line (the post
## _att_missile sends it to; the middle of the line first), then one a
## carried battery (scorpions) where it sets up (not Easy's, left where
## they stand), the rest before the heavy batteries (k % batteries, side by
## side MANTLET_GAP apart) where they set up (going, else standing); none of
## those: a line MANTLET_OUT from the gate.
static func _mantlet_spot(sim, side: int, k: int, n: int, g: int) -> Vector2i:
	var kn := AP.of(sim, side)
	var f: Vector2i = sim.gate_face(g)
	var posts: Array[Vector2i] = []
	var keys: Array[int] = []
	var lart: Array[int] = []
	var bats: Array[int] = []
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY:
			continue
		var c: int = sim.u_cls[u]
		if c == UT.CLS_MISSILE:
			var rk := _rank(sim, u, func(o): return sim.u_cls[o] == UT.CLS_MISSILE)
			var lat := _spread(rk.x, rk.y, kn[AP.S_MIS_SPREAD])
			var out: int = kn[AP.S_COVER_OUT] if UT.stat(sim.u_type[u], "m_arc") != 0 else kn[AP.S_STAGE_OUT]
			posts.append(_gate_point(sim, g, out, lat))
			keys.append(absi(lat) / M * 1000 + u)
		elif c == UT.CLS_ART and UT.stat(sim.u_type[u], "carried") != 0:
			if kn[AP.S_LART_PCT] > 0:
				lart.append(u)
		elif c == UT.CLS_ART:
			bats.append(u)
	# Missile posts, the middle of the line first.
	var order: Array[int] = []
	for p in posts.size():
		order.append(p)
	order.sort_custom(func(a, b): return keys[a] < keys[b])
	var base := Vector2i(-1, -1)
	var lat2 := 0
	if k < order.size():
		base = posts[order[k]]
	elif k < order.size() + lart.size():
		base = _set_up_at(sim, lart[k - order.size()])
	elif not bats.is_empty():
		var kb := k - order.size() - lart.size()
		var nb := bats.size()
		var per := (n - order.size() - lart.size() - kb % nb + nb - 1) / nb
		base = _set_up_at(sim, bats[kb % nb])
		lat2 = _spread(kb / nb, per, MANTLET_GAP)
	else:
		var kr := k - order.size() - lart.size()
		return _gate_point(sim, g, MANTLET_OUT, _spread(kr, n - order.size() - lart.size(), MANTLET_GAP))
	var d := maxi(BattleAI._d(f.x - base.x, f.y - base.y), 1)
	var ux := (f.x - base.x) * FM.TRIG_ONE / d
	var uy := (f.y - base.y) * FM.TRIG_ONE / d
	var x := base.x + (ux * MANTLET_BEFORE - uy * lat2) / FM.TRIG_ONE
	var y := base.y + (uy * MANTLET_BEFORE + ux * lat2) / FM.TRIG_ONE
	return Vector2i(clampi(x, 8 * M, sim.field_w - 8 * M), clampi(y, 8 * M, sim.field_h - 8 * M))


## Where battery u sets up: where it is going, else where it stands.
static func _set_up_at(sim, u: int) -> Vector2i:
	if sim.u_order[u] == O_MOVE:
		return Vector2i(sim.u_dx[u], sim.u_dy[u])
	return Vector2i(sim.u_ax[u], sim.u_ay[u])


## Mantlet q (on the ground) is set for its place `spot` against gate g: on
## the same line (its distance from the gate within MANTLET_SET_R of the
## place's), so it is carried again only when the line it screens moves;
## and (2026-11-16: the pieces start in a row across the army's old front,
## where a mantlet can stand on a battery's line but far to its side) its
## panel line within MANTLET_SET_R of the place.
static func _mantlet_set(sim, q: int, spot: Vector2i, g: int) -> bool:
	var f: Vector2i = sim.gate_face(g)
	if BattleAI._d(sim.q_x[q] - spot.x, sim.q_y[q] - spot.y) > sim.q_len[q] / 2 + MANTLET_SET_R:
		return false
	return absi(BattleAI._d(sim.q_x[q] - f.x, sim.q_y[q] - f.y) - BattleAI._d(spot.x - f.x, spot.y - f.y)) <= MANTLET_SET_R


## Attackers, army level: each of the side's mantlets on the ground away
## from its place, held by nobody, goes to the nearest spare foot unit that
## may carry it: light infantry or missile troops first, then any foot (never
## the ram's, a tower's or a ladder party, _equip_free).
static func _assign_mantlets(sim, side: int, g: int) -> void:
	for q in sim.n_eq:
		if sim.q_kind[q] != EQ_MANTLET or sim.q_side[q] != side or sim.q_state[q] != Q_GROUND:
			continue
		var rk := _mantlet_rank(sim, side, q)
		var spot := _mantlet_spot(sim, side, rk.x, rk.y, g)
		if _mantlet_set(sim, q, spot, g) or _holder(sim, side, q) >= 0:
			continue
		var best := -1
		var bk := 0
		for u in sim.n_units:
			var c: int = sim.u_cls[u]
			if (c != UT.CLS_INF and c != UT.CLS_MISSILE and c != UT.CLS_PIKE) or BattleAI.is_general(sim, u) or sim.t_mbat[sim.u_type[u]] != 0 \
					or not _equip_free(sim, u, side, q) or sim.pickup_refusal(sim, u, q) != "":
				continue
			var pref := 0 if c == UT.CLS_MISSILE or (c == UT.CLS_INF and _foot_key(sim, u) == 1) else 1
			var k: int = (pref * 100000 + BattleAI._d(sim.u_cx[u] - sim.q_x[q], sim.u_cy[u] - sim.q_y[q]) / M) * 1000 + u
			if best < 0 or k < bk:
				best = u
				bk = k
		if best >= 0:
			BattleAI._set_mode(sim, best, A_MANTLET)
			sim.u_ai_x[best] = q + 1
			BattleAI._count(sim, side, AP.C_SIEGE)


## A mantlet's unit (A_MANTLET, u_ai_x = the mantlet + 1): to the mantlet
## and picks it up, carries it to its place (_mantlet_spot) facing the gate
## and sets it down there; then (or once the approach is over, the mantlet
## gone or the unit caught in a fight) back to the plan. Returns true while
## it handled the unit.
static func _att_mantlet(sim, u: int, phase: int) -> bool:
	var side: int = sim.u_side[u]
	var q: int = sim.u_ai_x[u] - 1
	var g: int = sim.ai_gate[side]
	if phase != SP_APPROACH or g < 0 or q < 0 or q >= sim.n_eq or sim.q_kind[q] != EQ_MANTLET \
			or sim.q_side[q] != side or sim.q_state[q] == Q_WRECKED or sim.u_fighting[u] > 0 \
			or (sim.q_state[q] == Q_CARRIED and sim.q_unit[q] != u):
		_release(sim, u)
		return false
	var rk := _mantlet_rank(sim, side, q)
	var spot := _mantlet_spot(sim, side, rk.x, rk.y, g)
	if sim.q_state[q] == Q_GROUND:
		if _mantlet_set(sim, q, spot, g):
			_release(sim, u)  # set down in its place
			return false
		if sim.u_carry[u] >= 0:
			BattleAI._order(sim, u, {"type": ORDER_DROP}, 24)
		elif sim.u_pick[u] != q:
			var far := BattleAI._d(sim.u_cx[u] - sim.q_x[q], sim.u_cy[u] - sim.q_y[q]) > 40 * M
			BattleAI._order(sim, u, {"type": ORDER_PICKUP, "equip": q, "run": 1 if far else 0}, 25)
		return true
	if sim.u_order[u] == O_NONE and BattleAI._d(sim.u_ax[u] - spot.x, sim.u_ay[u] - spot.y) <= 6 * M:
		BattleAI._order(sim, u, {"type": ORDER_DROP}, 24)
		return true
	_go_home(sim, u, spot.x, spot.y, FM.atan2_a(sim.g_y[g] - spot.y, sim.g_x[g] - spot.x), 2)
	return true


# ---------------------------------------------------- destruction AI ---
# docs/AI.md 35 (2026-10-23): attacking batteries batter a wall stretch by
# the attacked gate (S_BATTER), a breach is an entry like a broken gate
# (the assault begins; the S_BREACH_UNITS foot nearest it go in through it
# first), defenders leave a stretch being battered down and a building
# about to fall, and the reserve holds a breach's inside edge (S_PLUG).
# Stateless: every choice is made again each think from the hashed state
# (ws_hp / ws_state / ws_hit_t, ob_hp, the units), so nothing new is kept.

const WS_STANDING := 0           # (BattleSim.WS_STANDING)
const TWR_TGT := -50000          # (BattleSim.TWR_TGT: u_gtarget of a battery ordered at a tower)
const A_PLUG := 38               # defender holding a breach's inside edge (u_ai_x = the stretch + 1)
const A_DCHARGE := 39            # defender charging shooters in the field (u_ai_x / u_ai_y = its post; docs/AI.md 41)
const WALL_BOLT := 80            # (BattleSim.GATE_BOLT: a flat shot's wall damage, x m_obj %)
const WALL_STONE := 360          # (BattleSim.GATE_STONE: a lobbed shot's)
const WALL_BLAST_K := 60         # (BattleSim.DESTR_BLAST_K: + this per metre of a bursting shell's blast)
const BATTER_HEAVY := 400        # a flat gun doing this to a wall a shot is a wall breaker (heavy guns 560); lighter flat guns (culverins 360, falconets 160) batter only when the side has no breaker nor a lobbing engine
const BATTER_GATE_R := 100 * M   # the stretch battered: its middle within this of the attacked gate
const BATTER_HIT_PCT := 40       # a battery batters only if its shots left at this % hits would breach the stretch
const WALL_HIT_RECENT := 100     # a stretch hit within this many ticks is under battering
const PLUG_REACT := 25 * M       # the plug fights attackers this near the breach's inside edge
const PLUG_GAP := 14 * M         # several plugs stand this far apart along it
const PLUG_BACK := 20 * M        # a deep breach's last plug stands this much further in (S_PLUG_DEEP)
const RUIN_COVER_R := 24 * M     # a unit leaving a failing building takes cover within this of its door


## Wall damage a shot of type ty's standard ammunition does (the
## destruction rule's: 0 for what never hurts a wall).
static func _wall_dmg(sim, ty: int) -> int:
	var k := UT.stat(ty, "m_ak")
	var ob: int = sim.t_k_obj[k] if k >= 0 and k < sim.t_k_obj.size() else 100
	var mk := UT.stat(ty, "m_kind")
	if mk == 1:
		return WALL_BOLT * ob / 100 * UT.stat(ty, "m_obj") / 100
	if mk == 2:
		var d := WALL_STONE * ob / 100
		if k >= 0 and k < sim.t_k_aoe.size() and sim.t_k_aoe[k] != 0:
			d += (UT.stat(ty, "m_blast") + sim.t_k_blast[k]) * WALL_BLAST_K / M
		return d
	return 0


## Battery o can batter walls (by its type: S_BATTER_DMG a shot, a working
## engine; not a tower's engine). `heavy`: a lobbing engine or a flat gun of
## BATTER_HEAVY or more.
static func _can_batter(sim, o: int, kn: PackedInt32Array, heavy: bool) -> bool:
	if sim.u_cls[o] != UT.CLS_ART or sim.u_state[o] != U_READY or sim.is_tower(o):
		return false
	var ty: int = sim.u_type[o]
	var d := _wall_dmg(sim, ty)
	if d < kn[AP.S_BATTER_DMG]:
		return false
	if heavy and UT.stat(ty, "m_kind") != 2 and d < BATTER_HEAVY:
		return false
	if sim.u_ammo[o] <= 0 and sim.u_reserve[o] <= 0:
		return false
	for k in sim.u_neng[o]:
		if sim.e_state[sim.u_eng0[o] + k] == 0:
			return true
	return false


## The stretch the side batters by gate g: standing, with a way through it
## once breached, not facing the sea, the citadel's only at the citadel's
## gate (`cit`; a West fort's walls at its gate), its middle within
## BATTER_GATE_R of the gate (S_BATTER_OPEN: its breach's outside point on
## open ground, not in a tower); nearest the gate, a stretch already hurt
## counting nearer (1 m per 10 hit points off: the batteries finish it).
## The same for every battery of the side (they focus). -1 none.
static func _batter_stretch(sim, side: int, g: int, cit: bool) -> int:
	if sim.ws_hp.is_empty() or g < 0:
		return -1
	if sim.fort_on != 0 and sim.ai_fort[side] != 2:
		return -1  # (the fort left be: no walls to break)
	var f: Vector2i = sim.gate_face(g)
	var best := -1
	var bs := 0
	var open_out: bool = AP.of(sim, side)[AP.S_BATTER_OPEN] != 0
	for sg in sim.ws_hp.size():
		if sim.ws_state[sg] != WS_STANDING or sim.ws_hp0[sg] <= 0 or (sim.ws_fl[sg] & MapGen.SEG_SEA) != 0:
			continue
		if ((sim.ws_fl[sg] & MapGen.SEG_CIT) != 0) != (cit and sim.fort_on == 0):
			continue  # (the citadel's wall only at its gate; a West fort's walls are its only ones)
		var mp: Vector2i = sim.seg_pt(sim, sg, sim.seg_len(sim, sg) / 2)
		var d := BattleAI._d(mp.x - f.x, mp.y - f.y)
		if d > BATTER_GATE_R or not sim.ws_way(sg):
			continue
		if open_out:
			var op: Vector2i = sim.ws_side_pt(sg, false)
			if (sim.nav_at(op.x, op.y) & (MapGen.NAV_GROUND | MapGen.NAV_DITCH)) == 0:
				continue  # (its breach's outside point in a tower: the storm could not get in by it; docs/AI.md 39)
		var s: int = d / M - (sim.ws_hp0[sg] - sim.ws_hp[sg]) / 1000
		if best < 0 or s < bs:
			best = sg
			bs = s
	return best


## The stretch attacking battery u batters now (gate g still shut: the
## approach, or the citadel's or the fort's gate in the assault, `cit`), -1
## none: S_BATTER on, within S_BATTER_T of the approach, an
## engine that breaks walls (lighter flat guns only when the side has no
## heavier), within the side's S_BATTER_PCT share (by unit index), and with
## shots enough left to breach it (BATTER_HIT_PCT of them hitting).
static func _batter_for(sim, u: int, g: int, kn: PackedInt32Array, cit: bool) -> int:
	var side: int = sim.u_side[u]
	if kn[AP.S_BATTER] == 0 or sim.tick - sim.ai_t[side] > kn[AP.S_BATTER_T]:
		return -1
	var heavy := false
	for o in sim.n_units:
		if sim.u_side[o] == side and _can_batter(sim, o, kn, true):
			heavy = true
			break
	if not _can_batter(sim, u, kn, heavy):
		return -1
	var k := 0
	var n := 0
	for o in sim.n_units:
		if sim.u_side[o] == side and _can_batter(sim, o, kn, heavy):
			if o < u:
				k += 1
			n += 1
	if k >= (n * kn[AP.S_BATTER_PCT] + 99) / 100:
		return -1
	var sg := _batter_stretch(sim, side, g, cit)
	if sg < 0:
		return -1
	# (2026-11-07: an artillery blow on a wall does WORKS_*_PCT % of a gate's, BattleSim._works_dmg; with
	# S_BATTER_POOL the side's batteries that can batter count together: they focus on the one stretch.)
	var shots: int = (sim.u_ammo[u] + sim.u_reserve[u]) * _wall_dmg(sim, sim.u_type[u]) * _works_pct(sim, sim.u_type[u]) / 100
	if kn[AP.S_BATTER_POOL] != 0:
		var lim := (n * kn[AP.S_BATTER_PCT] + 99) / 100
		var r := 0
		for o in sim.n_units:
			if sim.u_side[o] != side or not _can_batter(sim, o, kn, heavy):
				continue
			if o != u and r < lim:
				shots += (sim.u_ammo[o] + sim.u_reserve[o]) * _wall_dmg(sim, sim.u_type[o]) * _works_pct(sim, sim.u_type[o]) / 100
			r += 1
	var hit_pct: int = kn[AP.S_BATTER_POOL] if kn[AP.S_BATTER_POOL] > 0 else BATTER_HIT_PCT
	if shots * hit_pct / 100 < sim.ws_hp[sg] / 100:
		return -1  # (too weak to breach it in the battle's time: it shoots men)
	return sg


## The % of its gate damage an artillery blow of type ty does to a stretch or tower (BattleSim.WORKS_STONE_PCT /
## WORKS_BALL_PCT by the walls level).
static func _works_pct(sim, ty: int) -> int:
	var lv := clampi(sim.city_walls, 0, 3)
	return sim.WORKS_STONE_PCT[lv] if UT.stat(ty, "m_kind") == 2 else sim.WORKS_BALL_PCT[lv]


## Towers that fall (docs/AI.md 75): battery u may shoot tower t: an engine that breaks walls (_can_batter) whose
## shot left (with S_BATTER_POOL, the side's battering batteries' together at that % hitting; else its own at
## BATTER_HIT_PCT) would bring the tower down; else it keeps shooting men (a tower it cannot fell is not worth a stone).
static func _tower_shot_ok(sim, u: int, kn: PackedInt32Array, t: int) -> bool:
	if not _can_batter(sim, u, kn, false):
		return false
	var side: int = sim.u_side[u]
	var dmg := 0
	for o in sim.n_units:
		if sim.u_side[o] != side or (o != u and kn[AP.S_BATTER_POOL] == 0) or not _can_batter(sim, o, kn, false):
			continue
		dmg += (sim.u_ammo[o] + sim.u_reserve[o]) * _wall_dmg(sim, sim.u_type[o]) * _works_pct(sim, sim.u_type[o]) / 100
	var hit_pct: int = kn[AP.S_BATTER_POOL] if kn[AP.S_BATTER_POOL] > 0 else BATTER_HIT_PCT
	return dmg * hit_pct / 100 >= sim.tw_hp[t] / 100


## Towers that fall (docs/AI.md 75, AP.S_TOWER_HIT): the standing tower next to breach sg (within TOWER_BREACH_R of its
## middle, nearest first, ties by index) whose defence still covers the breach: a working tower engine on it, or a
## defending wall unit with men within TOWER_COVER_R of it; -1 none.
const TOWER_BREACH_R := 30 * M
const TOWER_COVER_R := 12 * M
static func _tower_cover(sim, sg: int) -> int:
	if sg < 0 or sim.tw_state.is_empty():
		return -1
	var mp: Vector2i = sim.seg_pt(sim, sg, sim.seg_len(sim, sg) / 2)
	var best := -1
	var bd := TOWER_BREACH_R + 1
	for t in sim.tw_state.size():
		if sim.tw_state[t] != WS_STANDING:
			continue
		var d: int = BattleAI._d(sim.tw_x[t] - mp.x, sim.tw_y[t] - mp.y) - sim.tw_r[t]
		if d >= bd:
			continue
		var cover := false
		for o in sim.n_units:
			if sim.u_side[o] != sim.city_def or sim.u_state[o] != U_READY or sim.u_alive[o] <= 0:
				continue
			if sim.is_tower(o) and sim.u_ammo[o] > 0 and sim.tw_at(sim.u_ax[o], sim.u_ay[o]) == t:
				cover = true
				break
			if sim.u_wall[o] > 0 and BattleAI._d(sim.u_cx[o] - sim.tw_x[t], sim.u_cy[o] - sim.tw_y[t]) < sim.tw_r[t] + TOWER_COVER_R:
				cover = true
				break
		if cover:
			best = t
			bd = d
	return best


## Where battery u stands to batter stretch sg: `out` before its aim point
## along the wall's outward line, `lat` aside (a flat gun: further aside
## until it has a clear line to the aim point).
static func _batter_spot(sim, u: int, sg: int, out: int, lat: int) -> Vector2i:
	var lob := UT.stat(sim.u_type[u], "m_kind") != 1
	var a: Vector2i = sim.ws_aim(sg, lob)
	var c := FM.cos_a(sim.ws_dir[sg])
	var s := FM.sin_a(sim.ws_dir[sg])
	var best := Vector2i(-1, -1)
	for off in [0, 20, -20, 40, -40]:
		var l: int = lat + off * M
		var x: int = clampi(a.x + (c * out - s * l) / FM.TRIG_ONE, 8 * M, sim.field_w - 8 * M)
		var y: int = clampi(a.y + (s * out + c * l) / FM.TRIG_ONE, 8 * M, sim.field_h - 8 * M)
		if best.x < 0:
			best = Vector2i(x, y)
		if lob:
			break
		if sim.lof_block(x, y, sim.height_at(x, y) + 1536, a.x, a.y, sim.height_at(a.x, a.y) + 1024, 0, 0, 8192) < 0:
			return Vector2i(x, y)
	return best


## The breach the attackers of `side` go in by: a breached stretch with a
## way through (not the citadel's, not facing the sea; not the fort's
## while it is left be), nearest the army. -1 none.
static func _wall_breach(sim, side: int) -> int:
	if sim.rub_n == 0 or sim.ws_state.is_empty():
		return -1
	if sim.fort_on != 0 and sim.ai_fort[side] != 2:
		return -1
	var c := _army_centre(sim, side)
	var best := -1
	var bd := 0
	for sg in sim.ws_state.size():
		if sim.ws_state[sg] == WS_STANDING or (sim.ws_fl[sg] & (MapGen.SEG_SEA | MapGen.SEG_CIT)) != 0:
			continue
		if not sim.ws_way(sg):
			continue
		var p: Vector2i = sim.ws_side_pt(sg, false)
		var d := BattleAI._d(p.x - c.x, p.y - c.y)
		if best < 0 or d < bd:
			best = sg
			bd = d
	return best


## Storming foot unit u outside the walls, among the S_BREACH_UNITS of its
## side nearest the breach (foot outside the town, by distance to its
## outside point, ties by index): it goes in through the breach at the run
## (to the rubble's inside edge; then it storms as any). True while it does.
static func _breach_go(sim, u: int, kn: PackedInt32Array) -> bool:
	var n: int = kn[AP.S_BREACH_UNITS]
	var c: int = sim.u_cls[u]
	if n <= 0 or (c != UT.CLS_INF and c != UT.CLS_PIKE):
		return false
	var side: int = sim.u_side[u]
	var sg := _wall_breach(sim, side)
	if sg < 0 or (sim.veg_bits(sim.u_cx[u], sim.u_cy[u]) & MapGen.V_URBAN) != 0:
		return false
	var ip: Vector2i = sim.ws_side_pt(sg, true)
	var op: Vector2i = sim.ws_side_pt(sg, false)
	if BattleAI._d(sim.u_ax[u] - ip.x, sim.u_ay[u] - ip.y) < 8 * M:
		return false
	var du := BattleAI._d(sim.u_cx[u] - op.x, sim.u_cy[u] - op.y)
	var k := 0
	for o in sim.n_units:
		if o == u or sim.u_side[o] != side or sim.u_state[o] != U_READY:
			continue
		var co: int = sim.u_cls[o]
		if (co != UT.CLS_INF and co != UT.CLS_PIKE) or BattleAI.is_char(sim, o) \
				or (sim.veg_bits(sim.u_cx[o], sim.u_cy[o]) & MapGen.V_URBAN) != 0:
			continue
		var d := BattleAI._d(sim.u_cx[o] - op.x, sim.u_cy[o] - op.y)
		if d < du or (d == du and o < u):
			k += 1
			if k >= n:
				return false
	var face: int = (sim.ws_dir[sg] + 512) & FM.ANGLE_MASK
	if sim.u_order[u] != O_MOVE or BattleAI._d(sim.u_dx[u] - ip.x, sim.u_dy[u] - ip.y) > 4 * M:
		BattleAI._move(sim, u, ip.x, ip.y, face, BattleAI._width(sim, u), 1 if c != UT.CLS_PIKE else 0, 3)
		BattleAI._count(sim, side, AP.C_SIEGE)
	return true


## Stretch sg is being battered down: under kn's S_WALL_LEAVE_PCT of its
## hit points and hit within WALL_HIT_RECENT.
static func _battered(sim, sg: int, kn: PackedInt32Array) -> bool:
	var pct: int = kn[AP.S_WALL_LEAVE_PCT]
	if pct <= 0 or sg < 0 or sg >= sim.ws_hp.size() or sim.ws_state[sg] != WS_STANDING:
		return false
	return sim.ws_hp[sg] * 100 < sim.ws_hp0[sg] * pct and sim.tick - sim.ws_hit_t[sg] <= WALL_HIT_RECENT


## A defender on a stretch being battered down (S_WALL_LEAVE_PCT) goes to
## a stretch joined to it through a tower that stands unbattered (fewer than
## two units of ours on it), else down to the ground behind it; one holding
## a building under S_RUIN_LEAVE_PCT of its hit points comes out to the
## nearest cover. True when it was ordered.
static func _leave_ruin(sim, u: int, kn: PackedInt32Array) -> bool:
	if sim.ws_hp.is_empty() and sim.ob_hp.is_empty():
		return false
	var side: int = sim.u_side[u]
	if sim.u_wall[u] > 0 and sim.u_stair[u] == 0 and sim.u_order[u] != O_MOVE and sim.t_fixed[sim.u_type[u]] == 0:
		var sg: int = sim.u_wall[u] - 1
		if not _battered(sim, sg, kn):
			return false
		var best := -1
		for e in 2:
			var nb: int = sim.ws_nb[sg * 2 + e]
			if nb < 0:
				continue
			var s2: int = nb / 2
			if s2 == sg or sim.ws_state[s2] != WS_STANDING or _battered(sim, s2, kn) \
					or sim.ws_hp[s2] * 3 < sim.ws_hp0[s2]:
				continue
			var occ := 0
			for o in sim.n_units:
				if o != u and sim.u_side[o] == side and sim.u_state[o] == U_READY and sim.u_wall[o] == s2 + 1:
					occ += 1
			if occ < 2:
				best = s2
				break
		if best >= 0:
			var p: Vector2i = sim.seg_pt(sim, best, sim.seg_len(sim, best) / 2)
			BattleAI._set_mode(sim, u, A_WALLU)
			sim.u_ai_x[u] = best + 1
			BattleAI._order(sim, u, {"type": 1, "x": p.x, "y": p.y, "facing": sim.ws_dir[best],
				"width": BattleAI._width(sim, u), "run": 1}, 2)
		else:
			var t: int = sim.seg_t(sim, sg, sim.u_ax[u], sim.u_ay[u])
			var wp: Vector2i = sim.seg_pt(sim, sg, t)
			var din: int = (sim.ws_in[sg] if sim.ws_in[sg] >= 0 else sim.wall_t) + 8 * M
			var gp: Vector2i = sim.open_snap(sim, wp.x - FM.cos_a(sim.ws_dir[sg]) * din / FM.TRIG_ONE,
				wp.y - FM.sin_a(sim.ws_dir[sg]) * din / FM.TRIG_ONE, MapGen.NAV_GROUND)
			BattleAI._order(sim, u, {"type": 1, "x": gp.x, "y": gp.y, "facing": sim.ws_dir[sg],
				"width": BattleAI._width(sim, u), "run": 1}, 2)
		BattleAI._count(sim, side, AP.C_SIEGE)
		return true
	if sim.occ_on != 0 and sim.u_occ[u] > 0 and kn[AP.S_RUIN_LEAVE_PCT] > 0:
		var b: int = sim.u_occ[u] - 1
		if b >= sim.ob_hp.size() or sim.ob_hp[b] * 100 >= sim.ob_hp0[b] * kn[AP.S_RUIN_LEAVE_PCT]:
			return false
		var cp := _cover_near(sim, u, sim.ob_dx[b], sim.ob_dy[b], b)
		BattleAI._set_mode(sim, u, A_RESERVE)
		sim.u_ai_x[u] = cp.x
		sim.u_ai_y[u] = cp.y
		BattleAI._order(sim, u, {"type": 1, "x": cp.x, "y": cp.y, "facing": sim.ob_face[b],
			"width": BattleAI._width(sim, u), "run": 1}, 2)
		BattleAI._count(sim, side, AP.C_SIEGE)
		return true
	return false


## Cover near (x, y) for unit u leaving building b: on rings of 8 / 16 / 24 m
## in 8 directions, the ground point with the most cover cells round it
## (_cover_score; not in building b's footprint), less 2 a ring out; ties:
## the first in that order. (x, y) itself (snapped to the ground) if none.
static func _cover_near(sim, u: int, x: int, y: int, b: int) -> Vector2i:
	var mask: int = sim._ground_mask(u)
	var best: Vector2i = sim.open_snap(sim, x, y, mask)
	var bs := -1
	var r := 8 * M
	var ring := 0
	while r <= RUIN_COVER_R:
		for k in 8:
			var a := k * 128
			var px: int = x + FM.cos_a(a) * r / FM.TRIG_ONE
			var py: int = y + FM.sin_a(a) * r / FM.TRIG_ONE
			if px < 8 * M or py < 8 * M or px > sim.field_w - 8 * M or py > sim.field_h - 8 * M:
				continue
			if (sim.nav_at(px, py) & MapGen.NAV_GROUND) == 0:
				continue
			var c: int = (py >> 11) * sim.ob_w + (px >> 11)
			if c >= 0 and c < sim.ob_cell.size() and sim.ob_cell[c] == b + 1:
				continue
			var s := _cover_score(sim, px, py) - 2 * ring
			if s > bs:
				bs = s
				best = Vector2i(px, py)
		r += 8 * M
		ring += 1
	return best


## The defenders' plug (S_PLUG, army level): each breach of the walls with a
## way through gets S_PLUG units of ours, the nearest first: reserve foot
## (A_RESERVE, A_PLAZA) or foot of the stack at a gate still shut (A_MOUTH:
## the stack waits for a gate nobody is breaking), not fighting, not in a
## building, not on a wall.
static func _plug_breaches(sim, side: int, kn: PackedInt32Array) -> void:
	var want: int = kn[AP.S_PLUG]
	if want <= 0 or sim.rub_n == 0 or sim.ws_state.is_empty():
		return
	for sg in sim.ws_state.size():
		if sim.ws_state[sg] == WS_STANDING or (sim.ws_fl[sg] & (MapGen.SEG_SEA | MapGen.SEG_CIT)) != 0 \
				or not sim.ws_way(sg):
			continue
		var have := 0
		for o in sim.n_units:
			if sim.u_side[o] == side and sim.u_state[o] != U_DESTROYED and sim.u_ai[o] == A_PLUG and sim.u_ai_x[o] == sg + 1:
				have += 1
		var ip: Vector2i = sim.ws_side_pt(sg, true)
		while have < want:
			var best := -1
			var bd := 0
			for o in sim.n_units:
				if sim.u_side[o] != side or sim.u_state[o] != U_READY or BattleAI.is_char(sim, o):
					continue
				var m: int = sim.u_ai[o]
				if m != A_RESERVE and m != A_PLAZA and not (m == A_MOUTH and sim.u_ai_x[o] >= 0 \
						and sim.u_ai_x[o] < sim.n_gates and sim.g_state[sim.u_ai_x[o]] == GATE_CLOSED):
					continue
				var c: int = sim.u_cls[o]
				if (c != UT.CLS_INF and c != UT.CLS_PIKE) or sim.u_wall[o] > 0 or sim.u_fighting[o] > 0:
					continue
				if sim.occ_on != 0 and (sim.u_occ[o] > 0 or sim.u_ocg[o] > 0):
					continue
				var d := BattleAI._d(sim.u_cx[o] - ip.x, sim.u_cy[o] - ip.y)
				if best < 0 or d < bd:
					best = o
					bd = d
			if best < 0:
				break
			BattleAI._set_mode(sim, best, A_PLUG)
			sim.u_ai_x[best] = sg + 1
			BattleAI._count(sim, side, AP.C_SIEGE)
			have += 1


## The plug: attackers within PLUG_REACT of the breach's inside edge are
## fought, else it holds that edge facing out. At a breach in walls
## S_PLUG_DEEP thick or more the last plug (by index, of two or more) is the
## second line PLUG_BACK further in, fighting what comes within PLUG_REACT of
## its own post (docs/AI.md 39).
static func _plug_unit(sim, u: int) -> void:
	var sg: int = sim.u_ai_x[u] - 1
	if sg < 0 or sg >= sim.ws_state.size():
		BattleAI._set_mode(sim, u, A_RESERVE)
		sim.u_ai_x[u] = sim.u_ax[u]
		sim.u_ai_y[u] = sim.u_ay[u]
		return
	var ip: Vector2i = sim.ws_side_pt(sg, true)
	var kn := AP.of(sim, sim.u_side[u])
	var k := 0
	var n := 0
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] and sim.u_state[o] == U_READY and sim.u_ai[o] == A_PLUG and sim.u_ai_x[o] == sg + 1:
			if o < u:
				k += 1
			n += 1
	var d: int = sim.ws_dir[sg]
	var second: bool = kn[AP.S_PLUG_DEEP] > 0 and sim.wall_t >= kn[AP.S_PLUG_DEEP] and n >= 2 and k == n - 1
	if second:
		# (A deep breach: the last plug is the second line, PLUG_BACK further
		# in, fighting what gets past the first; docs/AI.md 39.)
		ip = sim.open_snap(sim, ip.x - FM.cos_a(d) * PLUG_BACK / FM.TRIG_ONE, ip.y - FM.sin_a(d) * PLUG_BACK / FM.TRIG_ONE, sim._ground_mask(u))
		n -= 1
	if BattleAI._d(sim.u_ax[u] - ip.x, sim.u_ay[u] - ip.y) > 3 * PLUG_REACT and sim.u_fighting[u] == 0:
		var p0: Vector2i = sim.open_snap(sim, ip.x, ip.y, sim._ground_mask(u))
		_go_run(sim, u, p0.x, p0.y, sim.ws_dir[sg], 5, 1)
		return  # (led off chasing: back to the breach)
	if _engaged(sim, u):
		return
	var t := _nearest_attacker(sim, u, ip.x, ip.y, PLUG_REACT, false)
	if t >= 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != t:
			BattleAI._attack(sim, u, t, 0)
		return
	# (Several plugs: side by side along the rubble's inner edge.)
	var lat := 0 if second else _spread(k, maxi(n, 1), PLUG_GAP)
	var p: Vector2i = sim.open_snap(sim, ip.x - FM.sin_a(d) * lat / FM.TRIG_ONE, ip.y + FM.cos_a(d) * lat / FM.TRIG_ONE, sim._ground_mask(u))
	_go_run(sim, u, p.x, p.y, d, 5, 1)


## The citadel's wall (SEG_CIT) is breached somewhere with a way through:
## its gate shut no longer keeps the attackers out (docs/AI.md 35).
static func _cit_breached(sim) -> bool:
	if sim.rub_n == 0 or sim.fort_on != 0:
		return false
	for sg in sim.ws_state.size():
		if sim.ws_state[sg] != WS_STANDING and (sim.ws_fl[sg] & MapGen.SEG_CIT) != 0 and sim.ws_way(sg):
			return true
	return false


# ------------------------------------- loose ends after batch 3 (AI.md 39) ---

## Grenade unit u attacking a town (R_GREN_SIEGE; rows with the grenade
## ability): Use now at the nearest shut gate in reach and in a clear throw
## (BattleSim._gren_gate; not a West fort left be) or else the nearest enemy
## unit holding a building within its range; with neither, Hold in the
## approach while outside the town (no grenade spent on the way) and Auto
## after. In the approach, with the attacked gate shut and hacked or rammed,
## it goes up to 80 % of its range from the gate's face (Hold) and throws once
## it reaches; in the assault it storms (it is shock foot). Stateless: the
## wanted state is read again each think and ordered only when it differs.
## True when the unit's orders are this rule's (the caller returns).
static func _gren_siege(sim, u: int, phase: int, kn: PackedInt32Array) -> bool:
	if kn[AP.R_GREN_SIEGE] == 0 or (sim.t_abil[sim.u_type[u]] & (1 << UT.AB_GRENADE)) == 0 or sim.city_on == 0:
		return false
	var side: int = sim.u_side[u]
	if side == sim.city_def:
		return false
	var want := UT.AB_AUTO
	var tgt := -1
	if sim.u_ammo[u] > 0:
		var gg: int = sim._gren_gate(u)
		if gg >= 0 and gg == sim.cit_gate and sim.fort_on != 0 and sim.ai_fort[side] != 2:
			gg = -1  # (the fort left be)
		if gg >= 0:
			want = UT.AB_NOW
			tgt = -2 - gg
		elif sim.occ_on != 0:
			var rng: int = sim.mrange(u)
			var bd := 0
			for o in sim.n_units:
				if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.u_occ[o] <= 0 or sim.hidden_from(o, side):
					continue
				if not sim._in_range(u, o, rng):
					continue
				var d: int = sim._unit_dist(u, o)
				if tgt < 0 or d < bd:
					tgt = o
					bd = d
			if tgt >= 0:
				want = UT.AB_NOW
	var urban: bool = (sim.veg_bits(sim.u_cx[u], sim.u_cy[u]) & MapGen.V_URBAN) != 0
	if want == UT.AB_AUTO and phase == SP_APPROACH and not urban:
		want = UT.AB_HOLD
	var st: int = sim.ability_state(u, UT.AB_GRENADE)
	if st != want or (want == UT.AB_NOW and sim.u_abt[u] != tgt):
		BattleAI._ability(sim, u, UT.AB_GRENADE, want, tgt)
		BattleAI._count(sim, side, AP.C_SIEGE)
		return want == UT.AB_NOW
	if want == UT.AB_NOW:
		# (Thrown: the Use now's attack order runs; re-aimed if it lapsed.)
		if tgt <= -2:
			if sim.u_gtarget[u] != -2 - tgt:
				BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": -2 - tgt, "run": 0}, 0)
		elif sim.u_order[u] != O_ATTACK or sim.u_target[u] != tgt:
			BattleAI._attack(sim, u, tgt, 0)
		return true
	if sim.u_ammo[u] <= 0:
		return false
	var g: int = sim.ai_gate[side]
	if phase == SP_APPROACH and g >= 0 and sim.g_state[g] == GATE_CLOSED:
		var hacked := false
		for o in sim.n_units:
			if sim.u_side[o] == side and sim.u_state[o] == U_READY and (sim.u_ai[o] == A_HACK or sim.u_ai[o] == A_RAM):
				hacked = true
				break
		if hacked:
			var rk := _rank(sim, u, func(o): return (sim.t_abil[sim.u_type[o]] & (1 << UT.AB_GRENADE)) != 0)
			var spot := _gate_point(sim, g, sim.mrange(u) * 80 / 100, _spread(rk.x, rk.y, 12 * M))
			var face := FM.atan2_a(sim.g_y[g] - spot.y, sim.g_x[g] - spot.x)
			BattleAI._set_mode(sim, u, A_COVER)
			_go_home(sim, u, spot.x, spot.y, face, 10)
			return true
	if phase == SP_ASSAULT and not _street_ai(sim, side):
		_storm(sim, u)
		return true
	return false


## Native siege (docs/AI.md 45; R_TORCH_GATE): melee batter unit u (a batter row: the torch raiders) attacking a
## town is the gate party when the storm has no ram to work the gate: in the approach the attacked gate
## (ai_gate), in the assault a stormed West fort's gate or the citadel's, while it is shut and no ram of ours
## can still work a gate (_ram_avail): the batter ability's Use now at it (the men go to its face and strike
## it, BattleSim._update_mbat); else back to Auto and the grenadiers' rule for its fire pots (_gren_siege:
## Hold in the approach, Use now at a shut gate or a held house in reach). On a palisade it may batter a
## stretch instead (_torch_stretch, docs/AI.md 51), a ram notwithstanding. Ordered only when the wanted state
## differs. True while it batters.
static func _torch_gate(sim, u: int, phase: int, kn: PackedInt32Array) -> bool:
	if kn[AP.R_TORCH_GATE] == 0 or sim.t_mbat[sim.u_type[u]] == 0 or sim.city_on == 0:
		return false
	var side: int = sim.u_side[u]
	if side == sim.city_def:
		return false
	var g := -1
	if phase == SP_APPROACH:
		g = sim.ai_gate[side]
	elif phase == SP_ASSAULT and sim.cit_gate >= 0 and (sim.fort_on == 0 or sim.ai_fort[side] == 2):
		g = sim.cit_gate
	var st: int = sim.ability_state(u, UT.AB_BATTER)
	var sg := -1
	if g >= 0 and g < sim.n_gates and sim.g_state[g] == GATE_CLOSED and phase == SP_APPROACH:
		sg = _torch_stretch(sim, u, g)
	if g < 0 or g >= sim.n_gates or sim.g_state[g] != GATE_CLOSED or (sg < 0 and _ram_avail(sim, side) >= 0):
		if st == UT.AB_NOW:
			BattleAI._ability(sim, u, UT.AB_BATTER, UT.AB_AUTO, -1)
		return false
	if _engaged(sim, u):
		return true
	if sg >= 0:
		if st != UT.AB_NOW or sim.u_abt[u] != sg or sim.u_gtarget[u] != -2 - sg:
			BattleAI._ability(sim, u, UT.AB_BATTER, UT.AB_NOW, sg)
			BattleAI._count(sim, side, AP.C_SIEGE)
		return true
	BattleAI._set_mode(sim, u, A_HACK)  # (u_ai_x: the tick it reached the gate + 1, _torch_stretch)
	if sim.u_ai_x[u] == 0 and BattleAI._d(sim.u_cx[u] - sim.gate_face(g).x, sim.u_cy[u] - sim.gate_face(g).y) <= TORCH_AT_R:
		sim.u_ai_x[u] = sim.tick + 1
	if st != UT.AB_NOW or sim.u_abt[u] != -2 - g or sim.u_gtarget[u] != g:
		BattleAI._ability(sim, u, UT.AB_BATTER, UT.AB_NOW, -2 - g)
		BattleAI._count(sim, side, AP.C_SIEGE)
	return true


## The palisade stretch melee batter u batters in the approach instead of the attacked gate g (docs/AI.md 51;
## R_TORCH_GATE's rule), -1 none: on a walls-1 ring (BattleSim.mbat_palisade: stone takes nothing from the
## batter) when the gate already has a batterer (the side's ram still able to work it, or another batter unit
## sent at it: of two, the lower index keeps the gate), or it burns (the fire finishes it), or u has stood at it
## (within TORCH_AT_R) TORCH_WAIT ticks with no blow on it in the last TORCH_WAIT: the standing palisade stretch
## nearest g (middle within BATTER_GATE_R, a way through it once breached, its outside point on open ground) that
## no other unit of the side is battering (one unit a stretch, as the ladder parties). A stretch u already
## batters stays its own. Once breached the assault begins (the breach is an entry) and u storms through it.
const TORCH_AT_R := 15 * M     # a batter unit this close to the gate's face stands at it
const TORCH_WAIT := 400        # ticks (40 s) at the gate with no blow before it takes a stretch
static func _torch_stretch(sim, u: int, g: int) -> int:
	if sim.city_walls != 1 or sim.ws_state.is_empty():
		return -1
	var side: int = sim.u_side[u]
	var cur: int = sim.u_abt[u]
	if sim.ability_state(u, UT.AB_BATTER) == UT.AB_NOW and cur >= 0 and cur < sim.ws_state.size() \
			and sim.ws_state[cur] == WS_STANDING and sim.mbat_palisade(sim, cur):
		return cur
	var busy: bool = _ram_avail(sim, side) >= 0 or (g < sim.g_burn.size() and sim.g_burn[g] > 0)
	if not busy:
		for o in sim.n_units:
			if o != u and sim.u_side[o] == side and sim.u_state[o] == U_READY and sim.t_mbat[sim.u_type[o]] != 0 \
					and sim.u_gtarget[o] == g and (o < u or sim.u_gtarget[u] != g):
				busy = true
				break
	if not busy and sim.u_ai[u] == A_HACK and sim.u_ai_x[u] > 0 and sim.tick - (sim.u_ai_x[u] - 1) > TORCH_WAIT \
			and sim.tick - sim.g_hit_t[g] > TORCH_WAIT:
		busy = true
	if not busy:
		return -1
	var f: Vector2i = sim.gate_face(g)
	var best := -1
	var bd := 0
	for sg in sim.ws_state.size():
		if sim.ws_state[sg] != WS_STANDING or sim.ws_hp0[sg] <= 0 or (sim.ws_fl[sg] & MapGen.SEG_SEA) != 0 \
				or not sim.mbat_palisade(sim, sg) or not sim.ws_way(sg):
			continue
		var mp: Vector2i = sim.seg_pt(sim, sg, sim.seg_len(sim, sg) / 2)
		var d := BattleAI._d(mp.x - f.x, mp.y - f.y)
		if d > BATTER_GATE_R or (best >= 0 and d >= bd):
			continue
		var op: Vector2i = sim.ws_side_pt(sg, false)
		if (sim.nav_at(op.x, op.y) & (MapGen.NAV_GROUND | MapGen.NAV_DITCH)) == 0:
			continue
		var taken := false
		for o in sim.n_units:
			if o != u and sim.u_side[o] == side and sim.u_state[o] == U_READY and sim.u_gtarget[o] == -2 - sg:
				taken = true
				break
		if taken:
			continue
		best = sg
		bd = d
	return best


## Attacking siege battery u in the assault with no stretch to batter
## (R_BATTER_BLD): the building held by an enemy unit (standing) whose middle
## lies within R_BATTER_BLD of the storm's route (the side's way in: the
## breach's inside edge, else the attacked gate, else the army's middle; to
## the plaza) and within S_ART_REACH_PCT of the battery's range from where it
## stands, the nearest the way in first: Use now at it (the batter order's
## building target); once it falls, back to Auto. True while it batters one.
static func _batter_bld(sim, u: int, kn: PackedInt32Array) -> bool:
	var rr: int = kn[AP.R_BATTER_BLD]
	if rr <= 0 or sim.occ_on == 0 or sim.ob_state.is_empty() or (sim.t_abil[sim.u_type[u]] & (1 << UT.AB_BATTER)) == 0 \
			or sim.t_mbat[sim.u_type[u]] != 0 \
			or sim.t_fixed[sim.u_type[u]] != 0 or sim.u_ammo[u] <= 0:
		return false
	var side: int = sim.u_side[u]
	var lay: Dictionary = sim.map_info.get("city", {})
	if not lay.has("cx"):
		return false
	var px: int = int(lay["cx"]) * M
	var py: int = int(lay["cy"]) * M
	var e := _army_centre(sim, side)
	var sg := _wall_breach(sim, side)
	var g: int = sim.ai_gate[side]
	if sg >= 0:
		e = sim.ws_side_pt(sg, true)
	elif g >= 0 and g < sim.n_gates:
		e = Vector2i(sim.g_x[g], sim.g_y[g])
	var reach: int = int(sim.t_m_range[sim.u_type[u]]) * kn[AP.S_ART_REACH_PCT] / 100
	var mn: int = UT.stat(sim.u_type[u], "m_min")
	var best := -1
	var bt := 0
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.u_occ[o] <= 0:
			continue
		var b: int = sim.u_occ[o] - 1
		if b >= sim.ob_state.size() or sim.ob_state[b] != WS_STANDING:
			continue
		var a: Vector2i = sim.ob_aim(b)
		var da := BattleAI._d(a.x - sim.u_cx[u], a.y - sim.u_cy[u])
		if da > reach or da < mn:
			continue
		var on := _seg_near(e, Vector2i(px, py), a)
		if on.x > rr:
			continue
		if best < 0 or on.y < bt or (on.y == bt and b < best):
			best = b
			bt = on.y
	var st: int = sim.ability_state(u, UT.AB_BATTER)
	if best < 0:
		if st == UT.AB_NOW:
			BattleAI._ability(sim, u, UT.AB_BATTER, UT.AB_AUTO, -1)
		return false
	if st != UT.AB_NOW or sim.u_abt[u] != -2 - best or (sim.bld_tgt(u) != best and sim.art_resiting(u) != best):
		# (Not again while it is on its way to a spot with a line to it, docs/AI.md 80.)
		BattleAI._ability(sim, u, UT.AB_BATTER, UT.AB_NOW, -2 - best)
		BattleAI._count(sim, side, AP.C_SIEGE)
	return true


## Point p against the segment a-b: x the distance from it, y how far along
## it the nearest point lies (sim units from a).
static func _seg_near(a: Vector2i, b: Vector2i, p: Vector2i) -> Vector2i:
	var dx: int = b.x - a.x
	var dy: int = b.y - a.y
	var l2: int = dx * dx + dy * dy
	var t := 0
	if l2 > 0:
		t = clampi(((p.x - a.x) * dx + (p.y - a.y) * dy) * 1024 / l2, 0, 1024)
	var qx: int = a.x + dx * t / 1024
	var qy: int = a.y + dy * t / 1024
	return Vector2i(BattleAI._d(p.x - qx, p.y - qy), BattleAI._d(qx - a.x, qy - a.y))


# ------------------------------- defenders under musket fire (docs/AI.md 41) ---
# A West street defender (A_RESERVE at a street post, Average and Skilled:
# S_DEF_FIRE) hit by a missile within DF_HIT_T while enemy shooters that are
# not coming on (outside the town's urban ground, not moving) have it in
# their range: a musket line answers from a building near its post, a pike
# or shock unit charges the nearest of them within a charge's reach
# (_df_reach) when no enemy horse or pike stands within DF_GUARD_R of it
# (A_DCHARGE, back to its post after), anything else falls back along its
# street toward the plaza to the first point out of their reach or sight
# (_df_back), which becomes its post.

## Enemy shooters standing in the field with (x, y) in their range + pad
## (seen by u's side, ready, with shots, off the walls, outside the town's
## urban ground, not on the move), in index order.
static func _df_shooters(sim, u: int, x: int, y: int, pad: int) -> PackedInt32Array:
	var side: int = sim.u_side[u]
	var out := PackedInt32Array()
	for e in sim.n_units:
		if sim.u_side[e] == side or sim.u_state[e] != U_READY or sim.t_m_range[sim.u_type[e]] <= 0 \
				or sim.u_ammo[e] <= 0 or sim.u_wall[e] > 0 or sim.u_order[e] == O_MOVE or sim.hidden_from(e, side):
			continue
		if (sim.veg_bits(sim.u_cx[e], sim.u_cy[e]) & MapGen.V_URBAN) != 0:
			continue  # (in the town: the reserve's own rule fights it)
		if BattleAI._d(sim.u_cx[e] - x, sim.u_cy[e] - y) <= sim.mrange(e) + pad:
			out.append(e)
	return out


## The defender's rule under fire (from _reserve): true if it acted.
static func _df_fire(sim, u: int, kn: PackedInt32Array) -> bool:
	if kn[AP.S_DEF_FIRE] == 0 or sim.n_outer != 0 or not _street_row(sim, u) or not _street_ai(sim, sim.u_side[u]):
		return false
	if sim.tick - sim.u_hit_t[u] > DF_HIT_T or sim.u_fighting[u] > 0:
		return false
	if sim.u_cvb[u] >= 0:
		return false  # (at its cover spots: it shoots from there)
	var sh := _df_shooters(sim, u, sim.u_cx[u], sim.u_cy[u], 0)
	if sh.is_empty():
		return false
	var side: int = sim.u_side[u]
	var cls: int = sim.u_cls[u]
	if cls == UT.CLS_MISSILE and sim.occ_on != 0 and sim.u_ammo[u] > 0:
		# A musket line answers from a building near its post.
		var b: int = sim.occupy_near(u, sim.u_ai_x[u], sim.u_ai_y[u], DF_OCC_R)
		if b >= 0 and b < sim.ob_hp.size() and sim.ob_hp[b] * 100 < sim.ob_hp0[b] * kn[AP.S_RUIN_LEAVE_PCT]:
			b = -1
		if b >= 0 and sim.ob_sn[b] >= SP_OCC_MIN and sim.occupy_refusal(sim, u, b) == "":
			sim.u_ai_x[u] = sim.ob_dx[b]
			sim.u_ai_y[u] = sim.ob_dy[b]
			BattleAI._order(sim, u, {"type": ORDER_OCCUPY, "building": b, "run": 1}, 30)
			BattleAI._count(sim, side, AP.C_SIEGE)
			return true
	if (cls == UT.CLS_PIKE or cls == UT.CLS_INF) and sim.u_alive[u] * 100 >= sim.u_count0[u] * DF_CHARGE_MEN:
		# A pike or shock unit: at the nearest shooter within a charge's reach
		# with no horse or pike beside it.
		var best := -1
		var bd := 1 << 40
		for e in sh:
			var d := BattleAI._d(sim.u_cx[e] - sim.u_cx[u], sim.u_cy[e] - sim.u_cy[u])
			if d > _df_reach(sim, u, e) or d >= bd or _df_guarded(sim, e):
				continue
			bd = d
			best = e
		if best >= 0:
			var hx: int = sim.u_ai_x[u]
			var hy: int = sim.u_ai_y[u]
			BattleAI._set_mode(sim, u, A_DCHARGE)
			sim.u_ai_x[u] = hx
			sim.u_ai_y[u] = hy
			BattleAI._attack(sim, u, best, 1)
			BattleAI._count(sim, side, AP.C_SIEGE)
			return true
	if _df_safe(sim, sim.u_ai_x[u], sim.u_ai_y[u], sh):
		return false  # (its post is out of their reach: the reserve rule takes it there)
	var p := _df_back(sim, u, sh)
	if BattleAI._d(p.x - sim.u_ai_x[u], p.y - sim.u_ai_y[u]) < 4 * M:
		return false  # (nowhere further back: it holds)
	sim.u_ai_x[u] = p.x
	sim.u_ai_y[u] = p.y
	var face := FM.atan2_a(sim.u_cy[sh[0]] - p.y, sim.u_cx[sh[0]] - p.x)
	_go_run(sim, u, p.x, p.y, face, 4, 1)
	BattleAI._count(sim, side, AP.C_SIEGE)
	return true


## How far unit u charges shooter e: its run over e's reload (at most
## DF_RELOAD_MAX) x DF_CHARGE_PCT %.
static func _df_reach(sim, u: int, e: int) -> int:
	return sim.t_run[sim.u_type[u]] * clampi(sim.t_m_reload[sim.u_type[e]], 1, DF_RELOAD_MAX) * DF_CHARGE_PCT / 100


## An enemy horse or pike unit (ready) stands within DF_GUARD_R of unit e.
static func _df_guarded(sim, e: int) -> bool:
	for o in sim.n_units:
		if o == e or sim.u_side[o] != sim.u_side[e] or sim.u_state[o] != U_READY:
			continue
		if sim.u_cls[o] != UT.CLS_CAV and sim.u_cls[o] != UT.CLS_PIKE:
			continue
		if BattleAI._d(sim.u_cx[o] - sim.u_cx[e], sim.u_cy[o] - sim.u_cy[e]) <= DF_GUARD_R:
			return true
	return false


## Where unit u falls back to out of shooters `sh`: points DF_FB_STEP apart
## from its post toward the plaza (and SP_LAT_STEP either side, the
## nearer first), the first step with one out of every shooter's range +
## DF_PAD or out of its sight; at that step the one with the most cover
## (_cover_score; the first on ties). None before the plaza: the plaza.
static func _df_back(sim, u: int, sh: PackedInt32Array) -> Vector2i:
	var hx: int = sim.u_ai_x[u]
	var hy: int = sim.u_ai_y[u]
	var px: int = sim.plaza[0]
	var py: int = sim.plaza[1]
	var dx := px - hx
	var dy := py - hy
	var l := maxi(BattleAI._d(dx, dy), 1)
	var rx := -dy * SP_LAT_STEP / l
	var ry := dx * SP_LAT_STEP / l
	var gm: int = sim._ground_mask(u)
	var ra: int = sim.reach_at(hx, hy)
	var q := 1
	while q <= DF_FB_N:
		var a := mini(q * DF_FB_STEP, l)
		var bx := hx + dx * a / l
		var by := hy + dy * a / l
		var best := Vector2i(-1, -1)
		var bs := -1
		for k in [0, -1, 1, -2, 2]:
			var x: int = bx + rx * k
			var y: int = by + ry * k
			if (sim.nav_at(x, y) & gm) == 0 or sim.reach_at(x, y) != ra or not _df_safe(sim, x, y, sh):
				continue
			var sc := _cover_score(sim, x, y)
			if sc > bs:
				bs = sc
				best = Vector2i(x, y)
		if bs >= 0:
			return best
		if a >= l:
			break
		q += 1
	return sim.open_snap(sim, px, py, gm)


## (x, y) is out of every shooter's range + DF_PAD, or out of its sight.
static func _df_safe(sim, x: int, y: int, sh: PackedInt32Array) -> bool:
	var z: int = sim.height_at(x, y) + sim.LOF_BODY
	for e in sh:
		var de := BattleAI._d(sim.u_cx[e] - x, sim.u_cy[e] - y)
		if de > sim.mrange(e) + DF_PAD:
			continue
		if de > sim.mrange(e) * sim.ARC_OVER_WALL_PCT / 100 + DF_PAD and sim.lobber(e) \
				and sim.wall_cross_at(sim.u_cx[e], sim.u_cy[e], x, y) >= 0:
			continue  # (behind a wall, past its lob: docs/design/battle_sim.md "Lobbing over a wall")
		if sim.sight_line(sim.u_cx[e], sim.u_cy[e], sim.u_h[e] + sim.VIS_EYE, x, y, z):
			return false
	return true


## A defender charging shooters (A_DCHARGE; u_ai_x / u_ai_y its post): it
## fights its target while that stands; once it breaks or goes, or after
## DF_CHARGE_T with no contact, back to its post at the run (A_RESERVE).
static func _dcharge_unit(sim, u: int) -> void:
	if sim.u_fighting[u] > 0:
		return  # (in the melee: it fights on)
	var t: int = sim.u_target[u] if sim.u_order[u] == O_ATTACK else -1
	if t >= 0 and sim.u_state[t] == U_READY and sim.tick - sim.u_ai_t[u] < DF_CHARGE_T:
		return
	var hx: int = sim.u_ai_x[u]
	var hy: int = sim.u_ai_y[u]
	BattleAI._set_mode(sim, u, A_RESERVE)
	sim.u_ai_x[u] = hx
	sim.u_ai_y[u] = hy
	_go_run(sim, u, hx, hy, sim.u_dface[u], 4, 1)


## The reach of the enemy's guns from their deployment zone, for side's
## street posts (S_DEF_ZONE): the longest range among the enemy's foot and
## horse with missiles + DF_ZONE_PAD; 0 when the rule is off, the battle had
## no deployment (no zones) or the enemy has no shooters.
static func _df_zone_reach(sim, side: int) -> int:
	if sim.dep_z.is_empty() or AP.of(sim, side)[AP.S_DEF_ZONE] == 0:
		return 0
	var r := 0
	for e in sim.n_units:
		if sim.u_side[e] != side and sim.u_state[e] == U_READY and sim.u_cls[e] != UT.CLS_ART:
			r = maxi(r, sim.mrange(e))
	return r + DF_ZONE_PAD if r > 0 else 0


## Distance from (x, y) to side s's deployment zone (its nearest rectangle).
static func _df_zone_d(sim, s: int, x: int, y: int) -> int:
	var z: PackedInt32Array = sim.dep_z
	var best := 1 << 40
	for k in range(0, z.size(), 6):
		if z[k] != s:
			continue
		var cx := clampi(x, z[k + 2], z[k + 4])
		var cy := clampi(y, z[k + 3], z[k + 5])
		best = mini(best, BattleAI._d(cx - x, cy - y))
	return best


## The deployment of an AI town defence (BattleSim._setup_deploy): the army
## think's classification now (posts, buildings, stances: the orders a
## player gives), so the street units can be placed at their posts.
static func deploy_defenders(sim, side: int) -> void:
	sim.ai_phase[side] = SD_HOLD
	sim.ai_t[side] = sim.tick
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and not BattleAI.is_char(sim, u):
			_classify_defender(sim, u)


## Side's defence is set out in the deployment (BattleSim._setup_deploy): the
## street AI plays for it (a West open town) with S_DEF_ZONE.
static func deploys_posts(sim, side: int) -> bool:
	return _street_ai(sim, side) and AP.of(sim, side)[AP.S_DEF_ZONE] != 0


## Unit u (defending) is placed at its post in the deployment: a West street
## unit at a street post, with S_DEF_ZONE.
static func placed_at_post(sim, u: int) -> bool:
	return sim.u_ai[u] == A_RESERVE and sim.u_wall[u] == 0 and _street_ai(sim, sim.u_side[u]) and _street_row(sim, u) \
		and AP.of(sim, sim.u_side[u])[AP.S_DEF_ZONE] != 0


# ------------------------------------------------------------ the harbour ---
# docs/AI.md 50 (R_HARBOUR; Easy 0): amphibious units and the sea gate
# (BattleSim amph_on, harb; docs/design/battle_sim.md "Amphibious units and
# the sea gate (as built)").
##   attackers  an amphibious unit, when the sea gate's quay is reachable by
##              water and lies inside walls it cannot otherwise pass, paddles
##              to a staging point on the water off the sea gate, waits there
##              for the storm (the assault, or HARB_WAIT), goes in through the
##              passage onto the quay and, landed, storms as a ladder party
##              does once up: to the inside of the nearest shut outer gate to
##              unbar it, else into the town (_storm).
##   defenders  an enemy amphibious unit seen afloat within HARB_SEE_R of the
##              sea gate: one company (the nearest missile unit first, else
##              foot) holds the quay (A_HQUAY) against it. An own amphibious
##              unit in the town, while the walls hold, sorties once by water
##              out of the sea gate to the shore nearest the attackers'
##              missile units or engines within HSORTIE_R of the walls,
##              lands there and attacks them (A_HSORTIE), then comes back in.
const A_HARB := 40       # attacking amphibious unit by water (u_ai_x: 1 to the staging point, 2 in through the sea gate, 3 landed: the storming party; u_ai_y 1 once staged)
const A_HQUAY := 41      # defender holding the quay against amphibious attackers
const A_FFALL := 43      # a West fort town's shooter falling back onto the fort's walls (docs/AI.md 70; u_ai_x = the stretch + 1)
const FB_STRETCH_R := 100 * M   # ... onto a stretch whose walk's middle is this near the plaza's centre (else the nearest)
const FB_GATE_HOLD_R := 20 * M  # ... the fort's gate is not shut while one is this near it and no attacker is
const FB_GATE_IN := 8 * M       # the gate's holders stand this far inside it
const A_HSORTIE := 42    # defending amphibious unit's sortie (u_ai_x: 1 out to the landing, 2 landed and attacking, 3 done; u_ai_y the landing's 2 m cell)
const HARB_STAGE := 45 * M     # the staging point this far out beyond the sea gate's outside point
const HARB_WAIT := 600         # ... waited at for the storm at most this long (ticks), then in
const HARB_IN := 24 * M        # the quay (landing) point this far inside the sea gate's inside point
const QUAY_NEAR := 40 * M      # an open quay (a West town): an amphibious attacker this near it already is not sent round by water ...
const QUAY_LANDED := 25 * M    # ... and has landed with its anchor this near it, ashore
const HARB_SEE_R := 150 * M    # defenders hold the quay against amphibious attackers afloat this near the sea gate
const HARB_QUAY_R := 35 * M    # ... the quay's company attacks attackers this near its post (its missiles: within their range)
const HSORTIE_R := 250 * M     # a sortie by water goes for attacking shooters or engines this near an outer gate ...
const HSORTIE_WALL_R := 60 * M  # ... landing on the shore nearest the target, at least this far from the sea gate ...
const HSORTIE_IN := 20 * M     # ... its landing point this far on from the water's edge toward the target
const HSORTIE_FIGHT_R := 120 * M  # ... and attacks attackers this near it once landed
const HSORTIE_FIGHT_T := 600   # ... for at most this long (ticks), then back in by water before the attackers turn on it (hit and run)


## The quay inside the sea gate (where amphibious attackers land and its
## company stands): HARB_IN further in from harb's inside point, on open
## ground of the inside's piece; (-1, -1) without a sea gate.
static func _harb_in(sim) -> Vector2i:
	if sim.harb.size() < 6:
		if sim.quay.size() >= 4:
			return Vector2i(sim.quay[0], sim.quay[1])  # (a West open town: its quay, BattleSim._find_quay)
		return Vector2i(-1, -1)
	var ix: int = sim.harb[2]
	var iy: int = sim.harb[3]
	var dx: int = ix - sim.harb[4]
	var dy: int = iy - sim.harb[5]
	var l := maxi(FM.approx_len(dx, dy), 1)
	var p: Vector2i = sim.open_snap(sim, ix + dx * HARB_IN / l, iy + dy * HARB_IN / l, MapGen.NAV_GROUND)
	if sim.reach_at(p.x, p.y) < 0 or sim.reach_at(p.x, p.y) != sim.reach_at(ix, iy):
		return Vector2i(ix, iy)
	return p


## Where the landing faces from: the sea gate's middle, or (an open quay) a point 10 m out to sea from it.
static func _harb_front(sim) -> Vector2i:
	if sim.harb.size() >= 6:
		return Vector2i(sim.harb[4], sim.harb[5])
	return Vector2i(sim.quay[0] + sim.quay[2] * 10 * M / 4096, sim.quay[1] + sim.quay[3] * 10 * M / 4096)


## The staging point on the water off the sea gate (an open quay: HARB_STAGE out to sea from its water's edge).
static func _harb_stage(sim) -> Vector2i:
	if sim.harb.size() < 6:
		var d: int = HARB_STAGE + sim.QUAY_IN
		return sim.open_snap(sim, sim.quay[0] + sim.quay[2] * d / 4096, sim.quay[1] + sim.quay[3] * d / 4096, sim.NAV_WATER)
	var ox: int = sim.harb[0]
	var oy: int = sim.harb[1]
	var dx: int = ox - sim.harb[4]
	var dy: int = oy - sim.harb[5]
	var l := maxi(FM.approx_len(dx, dy), 1)
	return sim.open_snap(sim, ox + dx * HARB_STAGE / l, oy + dy * HARB_STAGE / l, sim.NAV_WATER)


## Attacking unit u (amphibious, R_HARBOUR): by water through the sea gate.
## True while the rule has it.
static func _harbour_att(sim, u: int, phase: int, kn: PackedInt32Array) -> bool:
	if kn[AP.R_HARBOUR] == 0 or not sim.amphib(u) or (sim.harb.size() < 6 and sim.quay.size() < 4) \
			or sim.u_side[u] == sim.city_def or sim.u_wall[u] > 0 or sim.u_ship[u] >= 0:
		return false
	var lp := _harb_in(sim)
	var ra: int = sim.reach_at(sim.u_ax[u], sim.u_ay[u])
	var rl: int = sim.reach_at(lp.x, lp.y)
	var open_q: bool = sim.harb.size() < 6  # (a West open town's quay: no walls between, so landed is "there")
	var dl := BattleAI._d(sim.u_ax[u] - lp.x, sim.u_ay[u] - lp.y)
	if sim.u_ai[u] != A_HARB:
		if phase == SP_PURSUE or rl < 0 or (not open_q and ra >= 0 and ra == rl) or (open_q and dl <= QUAY_NEAR):
			return false  # (already inside or on the quay, or the town as good as taken: the usual rules)
		var au: int = sim.reach_u(u, sim.u_ax[u], sim.u_ay[u])
		if au < 0 or au != sim.reach_u(u, lp.x, lp.y):
			return false  # (no way by water)
		BattleAI._set_mode(sim, u, A_HARB)
		sim.u_ai_x[u] = 1
		BattleAI._count(sim, sim.u_side[u], AP.C_SIEGE)
	var st: int = sim.u_ai_x[u]
	if st < 3 and ra >= 0 and ra == rl and (not open_q or (dl <= QUAY_LANDED and not sim.afloat(u))):
		# Landed on the quay: the storming party, not throwing from cover.
		st = 3
		sim.u_ai_x[u] = 3
		sim.u_ai_t[u] = sim.tick
		if sim.u_skirm[u] != 0:
			BattleAI._order(sim, u, {"type": ORDER_SKIRMISH, "on": 0}, 8)
	if st == 3:
		_harb_storm(sim, u)
		return true
	if _engaged(sim, u):
		return true
	var gf := _harb_front(sim)
	var gx: int = gf.x
	var gy: int = gf.y
	if st == 1:
		var sp := _harb_stage(sim)
		if BattleAI._d(sim.u_ax[u] - sp.x, sim.u_ay[u] - sp.y) > 12 * M and sim.u_ai_y[u] == 0:
			_go_run(sim, u, sp.x, sp.y, FM.atan2_a(gy - sp.y, gx - sp.x), 6, 1)
			return true
		if sim.u_ai_y[u] == 0:
			sim.u_ai_y[u] = 1  # (staged: the wait starts)
			sim.u_ai_t[u] = sim.tick
		if phase == SP_APPROACH and sim.tick - sim.u_ai_t[u] < HARB_WAIT:
			return true
		sim.u_ai_x[u] = 2
	_go_run(sim, u, lp.x, lp.y, FM.atan2_a(lp.y - gy, lp.x - gx), 4, 1)
	return true


## Landed amphibious attacker u: the ladder party's rule once over the wall:
## to the inside of the nearest shut outer gate to unbar it; none: storm.
static func _harb_storm(sim, u: int) -> void:
	if _engaged(sim, u):
		return
	var tg := -1
	var bd := 0
	for k in sim.n_gates:
		if sim.g_cit[k] != 0 or sim.g_state[k] != GATE_CLOSED:
			continue
		var d := BattleAI._d(sim.g_ix[k] - sim.u_cx[u], sim.g_iy[k] - sim.u_cy[u])
		if tg < 0 or d < bd:
			tg = k
			bd = d
	if tg < 0:
		_storm(sim, u)
		return
	if sim.u_gtarget[u] != tg or sim.u_order[u] != O_MOVE:
		if sim.u_order[u] == O_NONE and sim.u_gtarget[u] == tg:
			return  # (at its inside, unbarring)
		BattleAI._order(sim, u, {"type": ORDER_ATTACK, "target": -1, "gate": tg, "run": 1}, 0)


## Side `side` defending (R_HARBOUR): the quay's company and the sorties.
static func _harbour_def(sim, side: int) -> void:
	if sim.harb.size() < 6 and sim.quay.size() < 4:
		return
	var lp := _harb_in(sim)
	var gf := _harb_front(sim)
	var rl: int = sim.reach_at(lp.x, lp.y)
	var have := false
	for u in sim.n_units:
		if sim.u_side[u] == side and sim.u_state[u] == U_READY and sim.u_ai[u] == A_HQUAY:
			have = true
			break
	if not have:
		var threat := false
		for o in sim.n_units:
			if sim.u_side[o] == side or sim.u_state[o] != U_READY or not sim.amphib(o) or sim.hidden_from(o, side):
				continue
			var near := BattleAI._d(sim.u_cx[o] - gf.x, sim.u_cy[o] - gf.y) <= HARB_SEE_R
			if near and (sim.afloat(o) or (sim.harb.size() >= 6 and sim.reach_at(sim.u_ax[o], sim.u_ay[o]) == rl)):
				threat = true
				break
		if threat:
			var best := -1
			var bk := 0
			for u in sim.n_units:
				if sim.u_side[u] != side or sim.u_state[u] != U_READY or sim.u_wall[u] > 0 or sim.amphib(u) \
						or BattleAI.is_char(sim, u) or sim.reach_at(sim.u_ax[u], sim.u_ay[u]) != rl:
					continue
				var m: int = sim.u_ai[u]
				if m != A_RESERVE and m != A_PLAZA and m != A_MOUTH:
					continue
				var c: int = sim.u_cls[u]
				var mis: bool = c == UT.CLS_MISSILE and sim.u_ammo[u] > 0
				if not mis and c != UT.CLS_INF and c != UT.CLS_PIKE:
					continue
				var key := (0 if mis else 1 << 30) + BattleAI._d(sim.u_cx[u] - lp.x, sim.u_cy[u] - lp.y)
				if best < 0 or key < bk:
					best = u
					bk = key
			if best >= 0:
				BattleAI._set_mode(sim, best, A_HQUAY)
	# The sorties (the defender's own amphibious units), while the walls hold (a sea gate's town only).
	if sim.harb.size() < 6:
		return
	var hold := true
	for g in sim.n_gates:
		if sim.g_cit[g] == 0 and sim.g_state[g] != GATE_CLOSED:
			hold = false
	for sg in sim.ws_state.size():
		if sim.ws_state[sg] != WS_STANDING and (sim.ws_fl[sg] & (MapGen.SEG_SEA | MapGen.SEG_CIT)) == 0:
			hold = false
	if not hold:
		return
	for u in sim.n_units:
		if sim.u_side[u] != side or sim.u_state[u] != U_READY or not sim.amphib(u) or sim.u_ai[u] == A_HSORTIE or sim.u_ship[u] >= 0 \
				or sim.u_stair[u] != 0 or (sim.u_wall[u] == 0 and sim.reach_at(sim.u_ax[u], sim.u_ay[u]) != rl):
			continue  # (in the town or on its walls: a wall company comes down by a stair first)
		var t := _hsortie_target(sim, u)
		if t < 0:
			continue
		var c := _hsortie_landing(sim, u, t)
		if c < 0:
			continue
		BattleAI._set_mode(sim, u, A_HSORTIE)
		sim.u_ai_x[u] = 1
		sim.u_ai_y[u] = c
		BattleAI._count(sim, side, AP.C_SIEGE)


## The attackers' shooters or engines a sortie by unit u goes for: the
## nearest to u of those within HSORTIE_R of an outer gate (on open ground,
## not afloat, seen); -1 none.
static func _hsortie_target(sim, u: int) -> int:
	var best := -1
	var bd := 0
	var side: int = sim.u_side[u]
	for o in sim.n_units:
		if sim.u_side[o] == side or sim.u_state[o] != U_READY or sim.hidden_from(o, side) or sim.afloat(o):
			continue
		var c: int = sim.u_cls[o]
		if c != UT.CLS_MISSILE and c != UT.CLS_ART:
			continue
		var ng := 1 << 40
		for g in sim.n_gates:
			if sim.g_cit[g] == 0:
				ng = mini(ng, BattleAI._d(sim.u_cx[o] - sim.g_x[g], sim.u_cy[o] - sim.g_y[g]))
		if ng > HSORTIE_R or sim.reach_at(sim.u_cx[o], sim.u_cy[o]) < 0:
			continue
		var d := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
		if best < 0 or d < bd:
			best = o
			bd = d
	return best


## Where unit u's sortie lands for target t: the open 2 m cell beside the
## water on t's ground nearest t (every second cell, rows then columns), at
## least HSORTIE_WALL_R from the sea gate (out of the walls' shadow); -1 none.
static func _hsortie_landing(sim, u: int, t: int) -> int:
	var rt: int = sim.reach_at(sim.u_cx[t], sim.u_cy[t])
	var best := -1
	var bd := 0
	var w: int = sim.ob_w
	for j in range(1, sim.ob_h - 1, 2):
		for i in range(1, w - 1, 2):
			var c := j * w + i
			if sim.obs[c] != MapGen.C_OPEN or not sim._by_water(c):
				continue
			var px := (i << 11) + 1024
			var py := (j << 11) + 1024
			if BattleAI._d(px - sim.harb[4], py - sim.harb[5]) < HSORTIE_WALL_R or sim.reach_at(px, py) != rt \
					or sim.reach_u(u, px, py) != sim.reach_u(u, sim.harb[2], sim.harb[3]):
				continue
			var d := BattleAI._d(px - sim.u_cx[t], py - sim.u_cy[t])
			if best < 0 or d < bd:
				best = c
				bd = d
	if best < 0:
		return -1
	# (Ashore far enough for the whole company: HSORTIE_IN on toward the
	# target where that is open ground of the same piece.)
	var bx := ((best % w) << 11) + 1024
	var by := ((best / w) << 11) + 1024
	var dx: int = sim.u_cx[t] - bx
	var dy: int = sim.u_cy[t] - by
	var l := maxi(BattleAI._d(dx, dy), 1)
	var ix := bx + dx * mini(HSORTIE_IN, l) / l
	var iy := by + dy * mini(HSORTIE_IN, l) / l
	if (sim.nav_at(ix, iy) & MapGen.NAV_GROUND) != 0 and sim.reach_at(ix, iy) == rt:
		return (iy >> 11) * w + (ix >> 11)
	return best


## The quay's company: attacks attackers that come near the quay (missile
## units also those afloat in reach), else holds it facing the sea gate.
static func _quay_guard(sim, u: int) -> void:
	if _engaged(sim, u):
		return
	var lp := _harb_in(sim)
	if lp.x < 0:
		BattleAI._set_mode(sim, u, A_RESERVE)
		sim.u_ai_x[u] = sim.u_ax[u]
		sim.u_ai_y[u] = sim.u_ay[u]
		return
	var mis: bool = sim.u_cls[u] == UT.CLS_MISSILE and sim.u_ammo[u] > 0
	var r: int = maxi(HARB_QUAY_R, sim.mrange(u) * 9 / 10) if mis else HARB_QUAY_R
	var best := -1
	var bd := r
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY or sim.hidden_from(o, sim.u_side[u]):
			continue
		if not mis and sim.afloat(o):
			continue  # (no blows on the water)
		var d := BattleAI._d(sim.u_cx[o] - lp.x, sim.u_cy[o] - lp.y)
		if d < bd:
			best = o
			bd = d
	if best >= 0:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != best:
			BattleAI._attack(sim, u, best, 0)
		return
	var gf := _harb_front(sim)
	_go_home(sim, u, lp.x, lp.y, FM.atan2_a(gf.y - lp.y, gf.x - lp.x), 6)


## A defending amphibious unit's sortie (A_HSORTIE): out by water to its
## landing, then at the attackers there; with nobody left near it, back in
## by the sea gate to the quay, where it fights attackers who reach it.
static func _hsortie_unit(sim, u: int) -> void:
	var st: int = sim.u_ai_x[u]
	var c: int = sim.u_ai_y[u]
	var lx: int = ((c % sim.ob_w) << 11) + 1024
	var ly: int = ((c / sim.ob_w) << 11) + 1024
	if st == 1:
		if sim.reach_at(sim.u_ax[u], sim.u_ay[u]) == sim.reach_at(lx, ly) \
				and BattleAI._d(sim.u_ax[u] - lx, sim.u_ay[u] - ly) <= 30 * M:
			st = 2
			sim.u_ai_x[u] = 2
			sim.u_ai_t[u] = sim.tick
		else:
			var t0 := _hsortie_target(sim, u)
			var fc: int = sim.u_face[u] if t0 < 0 else FM.atan2_a(sim.u_cy[t0] - ly, sim.u_cx[t0] - lx)
			_go_run(sim, u, lx, ly, fc, 6, 1)
			return
	if st == 2 and sim.tick - sim.u_ai_t[u] >= HSORTIE_FIGHT_T:
		st = 3
		sim.u_ai_x[u] = 3  # (struck: back in before the attackers turn on it)
	if st == 2 and _engaged(sim, u):
		return
	if st == 2:
		var tt := _hsortie_target(sim, u)
		if tt >= 0:
			if sim.u_order[u] != O_ATTACK or sim.u_target[u] != tt:
				BattleAI._attack(sim, u, tt, 1)
			return
		var best := -1
		var bk := 0
		for o in sim.n_units:
			if sim.u_side[o] == sim.u_side[u] or sim.u_state[o] != U_READY or sim.hidden_from(o, sim.u_side[u]) or sim.afloat(o):
				continue
			var d := BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
			if d > HSORTIE_FIGHT_R:
				continue
			var key := d - (60 * M if sim.u_cls[o] == UT.CLS_MISSILE or sim.u_cls[o] == UT.CLS_ART else 0)
			if best < 0 or key < bk:
				best = o
				bk = key
		if best >= 0:
			if sim.u_order[u] != O_ATTACK or sim.u_target[u] != best:
				BattleAI._attack(sim, u, best, 1)
			return
		sim.u_ai_x[u] = 3  # (done: back in)
	var lp := _harb_in(sim)
	var t := _nearest_attacker(sim, u, sim.u_cx[u], sim.u_cy[u], 40 * M, false)
	if t >= 0 and not sim.afloat(t) and not sim.afloat(u) \
			and BattleAI._d(sim.u_ax[u] - lp.x, sim.u_ay[u] - lp.y) <= 60 * M:
		if sim.u_order[u] != O_ATTACK or sim.u_target[u] != t:
			BattleAI._attack(sim, u, t, 0)
		return
	if lp.x >= 0:
		_go_run(sim, u, lp.x, lp.y, FM.atan2_a(sim.harb[5] - lp.y, sim.harb[4] - lp.x), 8, 1)
