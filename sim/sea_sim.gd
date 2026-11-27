extends RefCounted
## Real-time sea battle (N3a; docs/DESIGN.md "Sea battles (as built, N3a)").
##
## A sibling of BattleSim, not a mode inside it: a sea battle has a handful
## of ships and no soldiers, so it shares none of BattleSim's per-man
## arrays, maps or engines; keeping it apart leaves every land battle (and
## Rome) byte-identical. It keeps the same discipline and the interface the
## lockstep layer needs (sim/lockstep.gd picks it for a scenario with
## "sea"): integer / fixed-point maths only (sim/fixed_math.gd: 1 m = 1024
## units, angles 0..1023 with 0 along +x and growing toward +y), the sim's
## own xorshift RNG, fixed iteration order (ship index), orders queued with
## (tick, player, seq), state_hash() over every state array, snapshot() /
## restore() of every script variable. A tick is 0.1 s (lockstep runs one
## per frame at 1x).
##
## Ships (index s, the scenario's "units" in order) are pieces with a
## position, a heading (x16 for smooth turns), a speed, a sail setting
## (stop / battle / full), hull, rigging and crew, troops aboard (they fight
## boardings), two broadsides (port 0, starboard 1) each loaded with a shot
## kind and reloading, a mode (hold course, sail to a point, engage a
## target, board a target, flee, hold a heading) and a state (u_state:
## fighting, struck, sunk, taken, fled).
##
## The wind blows from w_from (an angle) at w_str (0-100); it shifts a
## little every WIND_EVERY ticks (seeded, within WIND_SPAN of the start).
## Sailing without tacking (2026-11-12, docs/design/sea.md "Sailing without
## tacking"): a ship sails straight to where she is ordered on any heading;
## the wind only scales her speed by her angle off it (drive: DRIVE_UP %
## dead upwind, DRIVE_CLOSE % close-hauled at 45 degrees, 100 % from the
## beam to dead downwind, straight lines between); rowed ships ignore the
## wind. She turns the short way at her row's turn rate (less without
## steerage way). Land and shoals (a grid from "land": open sea, an island,
## a coast on the sides the campaign cell has land) stop ships; deep-draught
## ships run aground on shoals. Probes look down a lane her beam wide (sea
## pass 4) and steer round land, and a ship aground amidships works off
## once her bow points at open water. The fleets start
## clear of shoals and land (START_CLEAR_M, the leeward fleet LEE_ROOM_M to
## leeward and on both beams; _layout shifts the lines).
##
## Broadsides: each side fires all its working guns at once when loaded and
## a target lies in its arc (ARC) and in range of the loaded shot: round
## shot breaks the hull (and kills by splinters), chain the rigging (speed),
## grape the crew (short range). Each gun hits at a % by range, target
## size and the gun crew's quality; raking (from ahead or astern of the
## target) kills 1.5-2 x the men. Reload time grows when the crew is too
## thin to work the guns. Round shot can start a fire; a fire the crew does
## not put out can reach the magazine (the ship blows up and scorches her
## neighbours). Hull 0: she sinks.
##
## Boarding: a ship ordered to board sails alongside; close and at a low
## relative speed she grapples, both stop, and the crews fight it out on the
## decks (N3b, "deck melee" below): the defenders strike when the deck is
## lost, or the boarders are thrown back, or both crews are spent and the
## ships drift apart. With the scenario's "deck" 1 the sim does not resolve
## a boarding itself: deck_request() lists the grappled pairs and their
## crews and O_DECK applies an outside melee's result (the N3b hook, kept).
## (2026-11-16) Any ship of the side may join a friend's melee on the same
## ship (pooled boarding, _join_of); the first party holds the rail up to
## POOL_TICKS while a friend coming to board is within POOL_M. A grapple
## silences only the broadside on the grappled side (_grap_sides). A tall
## ship's great guns cannot bear on a low craft inside ST.DEAD_ZONE_M
## (under_guns); her small arms can (_small_arms).
##
## Deck melee (N3b): the two decks side by side as a small grid of
## DECK_CELL_M cells (each ship's length by her beam, masts in the way), the
## boarding party (DECK_BOARD_PCT % of the crew and every soldier aboard)
## against the defenders, as figures of a few men each (at most DECK_FIG a
## side: one is the captain and his mates). Every DECK_EVERY ticks each
## figure, in index order (reversed every other step), strikes the nearest
## enemy figure next to it (men x DECK_KILL_PM x atk / (atk + def), a
## figure on its own deck defending at DECK_BONUS_PCT), else fires its
## pistols / muskets / bows when loaded and in reach (shot % of its men
## hit), else steps a cell toward it. Arms come from the crew kit (the
## faction: ST.DECK_CREWS, the boarding quality bq on top) and the troops'
## unit rows (ST.DECK_LINE_SHOT by line); the captain fights at
## DECK_CAPTAIN_ATK %. Each side's morale falls with its losses (less while
## its captain stands; DECK_CAPT_LOSS when he falls). The defenders strike
## (taken: the existing capture) when their morale is gone or they are
## under DECK_BREAK_DEF % of the boarders; the boarders are thrown back
## when theirs is gone or they are under DECK_BREAK_ATT %; both at once or
## after DECK_MAX_TICKS: both crews are spent and the ships part.
##
## Fire (N3c): a fire has an intensity (s_burn 1..FIRE_MAX) that grows a
## little every second and is fought down by the crew (FIRE_FIGHT x the
## crew's share); it eats the hull by its intensity. Past MAG_LV each
## second rolls (sim RNG) for the magazine: she blows up, holing, killing
## and setting alight her neighbours within BLAST_M. Douse (O_DOUSE, s_douse;
## 2026-10-22): while she burns, all hands to the buckets: her guns neither
## fire nor reload (loaded guns keep their load), the crew fight the fire at
## DOUSE_FIGHT_PCT %, her men in a deck melee strike and fire at
## DOUSE_DECK_PCT %; off by itself the second the fire is out (refused with
## no fire, and for a fire ship). Fire ships (rows with
## "fire"): sailed at a mark (M_FIRE), lit when she can lie the course
## within FS_LIGHT_M, her crew lash the helm and take to the boat at
## FS_ABANDON_M; whatever she touches she grapples (FS_STICK_TICKS) and sets
## alight at FS_FIRE, feeding the blaze while alongside; she burns down
## and sinks. The battle AI sends her at the biggest enemy.
##
## Morale: hits, losses and raking lower it, quiet time restores it; a ship
## strikes her colours at 0, or when her crew or hull is nearly gone with an
## enemy near. A struck ship stops and is out of the fight; it is taken by
## the winner when the battle is decided. The battle is decided when a side
## has no ship fighting (sunk, struck, taken or fled off the map edge), or
## at the time limit by the fighting power left (ties: side 1, the
## defender).
##
## Battle AI (sides with ai_sides 1; every ship thinks every 10 ticks,
## staggered): flee to the far edge when beaten, else pick the nearest
## weakest enemy; board (coming up under her stern) when its boarding
## strength, with friends already boarding her, is BOARD_PCT % of the
## target's or more; else engage: from far off straight for her range on
## the target's windward side when that costs little (_closing: no more
## than WINDWARD_PCT % of the time to her lee side), else her lee side,
## then keep the broadside on at
## the shot's range, presenting the loaded side, rake when the geometry
## offers it; grape close, chain to cripple (boarders), round otherwise;
## flee when beaten or hopelessly outgunned. Full sail in the fight; no
## grape (a broadside loaded with it cannot fire beyond its short range).
##
## The flight rule (2026-10-21, docs/AI.md "Sea battle AI: the flight
## rule"): every FL_EVERY ticks the battle AI judges its fleet (_fleet_judge):
## its fighting strength (guns x hull % x guns served) against the enemy's
## and the exchange over the last 2 minutes (damage samples fl_hist). Under
## its skill's SEA_FLEE_RATIO (ai_skill: Easy 70, Average 50, Skilled 40 %)
## and losing the exchange, or half its ships crippled and under the ratio +
## FL_CRIP_ADD, the fleet flees (fl_on 1): every ship that can sail away
## (s_ffl) runs for the edge on the heading she leaves the field soonest by
## her polar before the enemy can get there (_escape_goal), firing at
## pursuers as she bears; a dismasted ship
## fights on. A ship off the edge has escaped (S_FLED). No enemy within
## FL_RALLY_M for a minute: it rallies (fl_on 2) and holds, hove to, until one
## comes within FL_HOLD_M (at most HOLD_TICKS); FL_CAP_TICKS of flight with no
## enemy within FL_CLEAR_M: withdrawn (every runner escaped). At the time
## limit a fleet in flight does not hold the field. The bar (2026-11-12): a
## fleet flees only under FL_SPENT_PCT % of its starting fighting
## strength (fl_s0), and no AI ship or fleet turns away in the first
## FL_EARLY_TICKS while its fleet has FL_FULL_PCT % of it (_may_flee).
##
## Galleys (R1, Rome's navy; docs/design/sea.md "Rome's navy"): rows with
## oars and no guns (ST.is_galley). The sail order (O_SAILS) is the stroke:
## 0 rest, 1 cruise (CRUISE_PCT % of vmax), 2 ramming speed (vmax) while
## the dash meter (s_dash, 1/10 s; the row's "dash" seconds full) lasts: it
## drains 10 a second at ramming speed and refills DASH_FILL a second off
## it; empty, she drops to cruise. A row with a "ram" whose bow meets an
## enemy hull inside her bow cone (RAM_CONE) closing at RAM_MIN or more
## rams (_rams, in _contacts): ram x closing / RAM_DIV hull, x2 with the
## strike within RAM_BEAM of her beam, half to both bow to bow; the rammer
## backs water (speed 0) RAM_BACK ticks and rams again after RAM_COOL. A
## "corvus" ship within grapple reach of an enemy at a relative speed up to
## CORVUS_REL drops the bridge and boards at once (not within CORVUS_COOL
## of her boarders being thrown back); over the corvus the deck bonus
## (DECK_BONUS_PCT) is her boarders', not the defenders' (k_cv). Her "marines" go into the
## troops (kit ST.DECK_MARINES unless given) and throw before contact: every
## `reload` seconds at the nearest enemy within MSL_M, crew only (the deck
## volley's DECK_SHOT_PM). Battle AI: a ram ship sets up SETUP_M off the
## target's beam and runs in at a right angle, dashing the last RUN_M m (for
## her stern quarter when faster: the diekplous), not with a tired crew (the
## meter under a third); a corvus ship closes and boards; a ram-less galley
## (the lembos) keeps clear of ships over twice her hull unless they are
## crippled or her side outnumbers theirs two to one, and engages at
## MSL_STAND; galleys flee straight away from the nearest enemy. The galley
## arrays (GAL_ARRAYS) are hashed only in a battle with a galley (gal_on), so
## every battle without one hashes as before.
##
## Collisions and the deployment (2026-11-12, docs/design/sea.md "Ship
## collisions and the sea deployment"): every ship under way keeps clear of
## other hulls by a look-ahead and the rule of the road (_give_way, section
## "collisions"), touching hulls bear away after UNSTICK_TICKS, deliberate
## contact (boarding, fire ships, rams) is never avoided; the fleets start in
## their order of battle by class, in ranks when wide, a hull and a half
## apart and clear of land (_layout); a scenario "deploy_time" starts in
## PH_DEPLOY (O_PLACE, O_READY; section "deployment"); the broadsides of a
## tick are chosen before any lands (_gunnery).

const FM := preload("res://sim/fixed_math.gd")
const ST := preload("res://sim/sea_types.gd")
const UT := preload("res://sim/unit_types.gd")
const Wx := preload("res://sim/wx.gd")

const U := 1024                  # units per metre
const TIME_LIMIT := 9000         # ticks (15 minutes)
const END_TICKS := 60            # after the decision, then `ended`
const FIELD_W := 2400            # metres
const FIELD_H := 1600
const CELL_M := 20               # land grid cell

# Ship states (u_state; 0 is what the lockstep layer calls U_READY).
const S_SAIL := 0
const S_STRUCK := 1
const S_SUNK := 2
const S_TAKEN := 3
const S_FLED := 4
const STATE_NAMES := ["fighting", "struck", "sunk", "taken", "escaped"]

# Modes.
const M_FREE := 0
const M_GOTO := 1
const M_ENGAGE := 2
const M_BOARD := 3
const M_FLEE := 4
const M_HEAD := 5
const M_FIRE := 6       # a fire ship sailing at her mark (s_tgt)

# Orders (types inside the lockstep's sim-order range, avoiding its special
# 8 withdraw-all, 13 ready and 20 works; 7 is what withdraw-all queues).
const O_SAIL := 1       # unit, x, y (metres): sail there (the course is planned by the wind)
const O_TARGET := 2     # unit, target: engage that ship (broadside on, focus fire)
const O_HOLD := 3       # unit: drop the order, hold the course
const O_SAILS := 4      # unit, on: 0 stop (heave to), 1 battle sail, 2 full sail
const O_FIRE := 5       # unit, on: fire at will (1) or only at the ordered target (0)
const O_SHOT := 6       # unit, on: ST.SHOT_* loaded at the next reload
const O_FLEE := 7       # unit: run for the map edge away from the enemy
const O_BOARD := 9      # unit, target: lay her alongside and board
const O_HEAD := 10      # unit, facing (angle 0..1023): hold that heading
const O_DECK := 11      # unit (boarder), target, on (1 boarders won), a, b (crews left): N3b deck result (outside melee, "deck" 1)
const O_LIGHT := 12     # unit (a fire ship): light her now (her crew take to the boat)
const O_READY := 13     # who: player `who` is ready to start (the deployment; BattleSim.ORDER_READY's number, as lockstep sends it)
const O_DOUSE := 14     # unit, on: 1 all hands to the buckets (only while she burns), 0 back to the guns
const O_PLACE := 15     # unit, x, y (m), facing (angle 0..1023, -1 keep): her start place (the deployment, inside her side's zone)
const O_LAST := 15
const PH_BATTLE := 0    # phase (2026-11-12, the sea deployment)
const PH_DEPLOY := 1

const ARC := 120                 # half-width of a broadside's arc (angle units, ~42 deg)
const SAIL_PCT := [0, 75, 100]
const BOARD_MAX_TICKS := 600
const DECK_BONUS_PCT := 125      # defenders on their own deck
const FIRE_PM := 5               # per mille per round-shot hit: a fire starts
const FIRE_START := 60           # a fire's intensity when it starts (FIRE_MAX at most)
const FIRE_GROW := 25            # intensity a second (+ a roll of up to FIRE_GROW_ROLL)
const FIRE_GROW_ROLL := 20
const FIRE_FIGHT := 45           # intensity a second the crew beats down (at full crew)
const FIRE_MAX := 1000
const DOUSE_FIGHT_PCT := 200     # Douse: the crew fight the fire at this % (guns silent: neither fire nor reload)
const DOUSE_DECK_PCT := 50       # ... and her men strike and fire in a deck melee at this % (the rest at the buckets)
const DOUSE_BOARD_M := 200       # the battle AI does not douse with an enemy this close coming to board her
const FIRE_HULL := 120000        # hull lost a second: hull0 x intensity / FIRE_HULL (at least 1)
const MAG_LV := 500              # past this intensity the magazine may go ...
const MAG_DIV := 4               # ... at (intensity - MAG_LV) / MAG_DIV per mille a second
const BLAST_FIRE := 250          # intensity of the fires a blast starts in its neighbours
const BLAST_M := 70
# Fire ships (N3c).
const FS_LIGHT_M := 200          # lit this close to her mark (when she can lie the course to it)
const FS_ABANDON_M := 80         # her crew lash the helm and take to the boat this close ...
const FS_LIGHT_OARS_M := 80      # a rowed fire ship is lit this close (she cannot outrun a ship under sail for long)
const FS_ABANDON_OARS_M := 25    # ... a rowed fire ship's paddlers this close (the fire canoe, 2026-11-01: rowed, she
                                 # slows to a drift without them, so they paddle her nearly alongside)
const FS_ABANDON_TICKS := 300    # ... or this long after she is lit
const FS_STICK_TICKS := 250      # her grapnels hold her alongside what she touched
const FS_FIRE := 400             # the intensity she gives what she touches (+ FS_FEED a second alongside)
const FS_FEED := 80
const FS_SPREAD_M := 25          # sparks: ships this close to a burning fire ship catch (FS_SPREAD_PCT % a second)
const FS_SPREAD_PCT := 25
const FS_BURN_PCT := 2           # % of her hull a burning fire ship loses a second
# Deck melee (N3b).
const DECK_CELL_M := 2           # metres a deck cell
const DECK_FIG := 24             # figures a side at most (one is the captain)
const FIG := DECK_FIG * 2        # figure slots per boarding (per boarder ship)
const DECK_EVERY := 2            # ticks between deck steps
const DECK_MOVE := 3             # a figure steps a cell every this many deck steps
const DECK_KILL_PM := 14         # per mille of a figure's men killing a man a deck step (even atk / def: half)
const DECK_SHOT_PM := 5          # per mille of a volley's men hitting, per shot % (crowded rails, smoke)
const DECK_MAX_TICKS := 450      # both crews spent: the ships part
const DECK_BOARD_PCT := 75       # % of the boarder's crew that go across (the rest work the ship)
const CANOE_DECK_PCT := 95       # (2026-11-01) % of a dugout's crew that go across (no sails to work; paddlers fight)
const DECK_BREAK_DEF := 30       # defenders under this % of the boarders: the deck is lost, she strikes
const DECK_BREAK_ATT := 45       # boarders under this % of the defenders: thrown back
const DECK_MOR_LOSS := 100        # morale a side loses for losing all its men (by the share lost)
const DECK_CAPT_LOSS := 30       # morale a side loses when its captain falls
const DECK_RUSH := 10            # boarders' morale on top of their ship's (the rush across)
const TK_MAX := 3                # troop kits a ship (by unit type)
const TKP := 7                   # per kit: pct of the troops, atk, def, shot %, range, volleys, reload
const WIND_EVERY := 300
const WIND_SPAN := 100           # angle units either side of the start wind (~35 deg)
const EDGE_M := 90               # ships keep this far from the edge unless fleeing
const RANGE_PREF := [165, 140, 70]   # metres: the range a ship engages at, by shot
# Points of sail (sailing without tacking, 2026-11-12): drive % by the angle off the wind, straight lines between.
const DRIVE_UP := 55             # dead upwind
const DRIVE_CLOSE := 75          # close-hauled, DRIVE_CLOSE_A off the wind
const DRIVE_CLOSE_A := 128       # angle units (45 deg); 100 % from DRIVE_REACH_A (the beam) to dead downwind
const DRIVE_REACH_A := 256
const TURN_ASTERN := 448        # angle units (157 deg): a turn this far round goes to starboard whichever way is shorter
const WINDWARD_PCT := 125        # the battle AI closes on the windward side when that takes at most this % of the time to the lee side
const SEA_ROOM_M := 400          # the battle AI shortens sail close to the enemy with less clear water than this ahead
const START_CLEAR_M := 300       # no shoal (nor land, where the field allows) this close to a start line
const CANOE_BOARD_PCT := 100   # (2026-11-01) a native dugout boards at this % (she has no broadside to trade)
const CANOE_PACK_PCT := 100      # (2026-11-01) the dugout pack goes for a gunned ship its free dugouts can carry at this %
const BOARD_PCT := 160          # the battle AI boards when its boarding strength is this % of hers (or more)
const POOL_TICKS := 100          # (2026-11-16, pooled boarding) boarders short of DECK_BREAK_ATT hold the rail this long
const POOL_M := 150              # ... while a friend coming to board the same ship is this close to her
const PACK_M := 500              # (2026-11-16, the AI) free friends this close to her board with a ship (the boarding pack)
const PACK_JOIN := 300           # ... a ship of the pack counts an enemy its friends board this much nearer
const PACK_WAIT_M := 100         # ... and one this much nearer her than the pack's last waits outside her guns' reach
const LOW_KEEP_M := 220          # a tall AI ship turns her broadside on a low enemy craft this close ...
const KEEP_OFF := false          # ... (switched off 2026-11-16: it undid the dead zone, 4 piraguas on a galleon 39 -> 0 / 72)
const HOLD_TICKS := 1800         # a rallied fleet holds at most this long (3 min; the flight rule)
const AV_T := 120                # (2026-11-12, collisions) ticks a ship looks ahead for hulls on her course (12 s)
const AV_STEP := 48              # ... the headings tried either way in steps of this (17 degrees) ...
const AV_STEPS := 6              # ... up to this many (100 degrees)
const AV_CLR_PCT := 40           # clear water kept between two hulls: this % of their two lengths ...
const AV_CLR_M := 12             # ... plus this (the contact rule touches at 30 %)
const AV_SLOW := 35              # % of her speed while no heading is clear
const AV_HYST_PCT := 125         # a ship giving way goes back to her course only with this % of the clearance
const UNSTICK_TICKS := 30        # two hulls touching this long (not grappled) back off and bear away
# (2026-11-13) The AI's light ships held behind its line (docs/design/sea.md "Light ships behind the line").
const LT_PCT := 45               # a light ship: her broadside weight (guns x gun) under this % of her fleet's heaviest ...
const LT_ENEMY_PCT := 34         # ... and under this % of the enemy fleet's heaviest (a sloop is not outclassed by a brigantine)
const LT_BACK_M := 180           # her station: this far behind her line's middle, away from the enemy's middle ...
const LT_SPREAD_M := 70          # ... the light ships this far apart across it ...
const LT_CLEAR_M := 40           # ... and at least this far beyond an enemy line ship's round-shot range
const LT_SETTLE := 300           # released this long after the lines have exchanged fire (30 s) ...
const LT_WAIT := 600             # ... or this long after the battle's first broadside at the latest (60 s)
const LT_BAR := 50               # released, under this % hull or crew she keeps off a fresh enemy line ship ...
const LT_FRESH := 75             # ... (one at this % hull and crew or more, not grappled)
const LT_FRESH_COST := 400       # released, a fresh enemy line ship counts this much farther off as a target
const LT_PRIZE_M := 700         # ... and with no prey she boards a struck enemy this close (a prize)
const LT_PREY := 200             # ... a grappled or half-sunk enemy this much nearer
const LEE_ROOM_M := 500          # the leeward fleet starts with this much clear water to leeward and on both beams
# The flight rule (sea balance, 2026-10-21; docs/AI.md "Sea battle AI: the flight rule"): the battle AI judges its
# fleet every FL_EVERY ticks and breaks off when it is losing.
const EASY := 0                  # ai_skill (the scenario's "ai_skill" per side; sim/ai_profile.gd's levels)
const AVERAGE := 1
const SKILLED := 2
const FL_EVERY := 100            # ticks between the fleet's judgements (and the damage samples)
const FL_HIST := 12              # samples of the exchange kept: the trend over the last 2 minutes
const SEA_FLEE_RATIO := [70, 50, 40]  # by skill: it flees below this % of the enemy's fighting strength (losing the exchange)
const FL_CRIP_ADD := 20          # ... or below that + this % with half its ships crippled or taken
const FL_TREND_MIN := 150        # damage taken in the 2 minutes (1000 = a ship's hull or crew) for a trend at all
const FL_RIG_PCT := 15           # rigging under this %: she cannot sail away (she fights on or strikes)
const FL_RALLY_M := 600          # no enemy this close ...
const FL_RALLY_TICKS := 600      # ... for this long (1 minute): the fleet stops fleeing and holds
const FL_CAP_TICKS := 2400       # fleeing this long (4 minutes) with no enemy within FL_CLEAR_M: withdrawn
const FL_CLEAR_M := 300
const FL_HOLD_M := 800           # rallied, the fleet holds until an enemy comes this close (at most HOLD_TICKS)
const FL_SPENT_PCT := 70         # (2026-11-12) the fleet flees only under this % of its starting strength (fl_s0)
const FL_EARLY_TICKS := 1200     # ... and no AI ship or fleet turns away this early (2 minutes) ...
const FL_FULL_PCT := 80          # ... while its fleet has this % of its starting strength or more
# Galleys (R1, Rome's navy). Speeds in the sim's units (1/1024 m a tick: 100 is about 1 m/s).
const CRUISE_PCT := 65           # the cruising stroke (O_SAILS 1), % of vmax; 2 is vmax while the dash meter lasts
const DASH_FILL := 3             # dash meter (1/10 s) refilled a second off ramming speed (it drains 10 a second at it)
const RAM_MIN := 300             # closing speed for a ram (about 2.9 m/s)
const RAM_CONE := 85             # the rammer's bow cone either side of her heading (30 degrees)
const RAM_DIV := 600             # hull damage = ram x closing speed / RAM_DIV
const RAM_BEAM := 128            # the strike within this of a right angle to her keel (45 degrees): x2
const RAM_BACK := 40             # ticks the rammer backs water (speed 0) after the blow
const RAM_COOL := 60             # ticks before she can ram again (a push is not a ram)
const CORVUS_REL := 500          # the corvus drops at a relative speed up to this
const CORVUS_COOL := 300         # ticks after her boarders are thrown back before it drops again
const MSL_M := 60                # the marines' javelins and arrows reach this far before contact
const MSL_STAND := 40            # a galley without a ram engages at this range
const RUN_M := 60                # a ram run dashes the last RUN_M metres (bow to her side)
const SETUP_M := 120             # a ram ship sets up her run this far off the target's beam

# ---- lockstep interface (duck-typed like BattleSim) ----
var n_units := 0
var u_side := PackedInt32Array()
var u_state := PackedInt32Array()
var u_hand := PackedInt32Array()     # always -1 (no war dogs at sea)
var u_pack := PackedInt32Array()
var u_char := PackedInt32Array()
var ch_on := 0
var dep_on := 0          # (2026-11-12) the battle starts with a deployment (scenario "deploy_time"); hashed only then
var dep_need := 0        # bit per player who must be ready (lockstep keeps it: the players taking part)
var phase := PH_BATTLE
var dep_ticks := 0       # the countdown's length (ticks; -1 none: it waits for every player's Ready)
var dep_left := 0        # ticks left while deploying
var dep_ready := 0       # bit per player who is ready
var dep_z := PackedInt32Array([0, FM.TRIG_ONE, START_APART_M / 2, 0, FM.TRIG_ONE, START_APART_M / 2])  # per side: the layout axis x, y (side 0 toward +axis), metres off the middle
var ai_sides := PackedInt32Array([0, 1])
var ai_skill := PackedInt32Array([AVERAGE, AVERAGE])
var fl_on := PackedInt32Array([0, 0])      # the flight rule, per side: 1 the fleet is fleeing
var fl_t := PackedInt32Array([-1, -1])     # ... since this tick
var fl_far := PackedInt32Array([-1, -1])   # ... with no enemy within FL_RALLY_M since this tick (-1: one is)
var fl_hist := PackedInt32Array()          # FL_HIST damage samples per side (side x FL_HIST + slot)
var fl_s0 := PackedInt32Array([0, 0])      # (2026-11-12) each side's fighting strength at the start (_fl_strength)
var lt_on := PackedInt32Array()            # (2026-11-13) per ship: 1 a light ship held behind her line (AI sides; _lt_setup)
var lt_fx := PackedInt32Array([0, 0])      # ... per side: 1 once a ship of its line (gunned, not light) has fired
var lt_t0 := -1                            # ... the battle's first broadside (tick)
var lt_t1 := -1                            # ... the tick a line ship of each side had fired
var gal_on := 0                            # (R1) 1: a galley in the battle (the galley arrays are hashed)
var stat_fl := PackedInt32Array([0, 0, 0, 0])  # view / probe: fleet flights, rallies, withdrawals, wins on the clock refused
var s_rank := PackedInt32Array()           # (2026-11-26, the index-order edge) per ship: her place among her side's ships
var ordr := PackedInt32Array()             # ... the tick's ship order: rank by rank, the side going first by _first_side()
var pending_orders: Array = []
var _order_seq := 0

# ---- hashed state ----
var tick := 0
var rng_state := 1
var winner := -1
var decided_tick := -1
var ended := 0
var time_limit := TIME_LIMIT
var field_w := FIELD_W
var field_h := FIELD_H
var seed_value := 1
var w_base := 0
var w_from := 0
var w_goal := 0
var w_str := 80
var deck_on := 0
var ter_hash := 0
var s_type := PackedInt32Array()
var s_x := PackedInt32Array()
var s_y := PackedInt32Array()
var s_h16 := PackedInt32Array()
var s_want := PackedInt32Array()
var s_spd := PackedInt32Array()
var s_sail := PackedInt32Array()
var s_hull := PackedInt32Array()
var s_hull0 := PackedInt32Array()
var s_crew := PackedInt32Array()
var s_crew0 := PackedInt32Array()
var s_rig := PackedInt32Array()
var s_rig0 := PackedInt32Array()
var s_troops := PackedInt32Array()
var s_q := PackedInt32Array()
var s_bq := PackedInt32Array()
var s_mor := PackedInt32Array()
var s_mode := PackedInt32Array()
var s_tx := PackedInt32Array()
var s_ty := PackedInt32Array()
var s_tgt := PackedInt32Array()
var s_fire := PackedInt32Array()
var s_shot := PackedInt32Array()
var s_ld := PackedInt32Array()       # 2 per ship: the shot loaded (port, starboard)
## Weather (2026-11-09; sim/wx.gd, docs/design/sea.md): the scenario's "weather", parsed at setup. The guns reload
## slower in rain and snow and reach no further than the sight; the wind is the sea sim's own and untouched.
## Hashed only when some tier is set (wx_on).
var wx_t := PackedInt32Array([0, 0, 0, 0, 0])
var wx_on: int = 0
var wx_rl: int = 0       # the guns' reload, % longer
var wx_sight: int = 0    # metres a ship's guns reach at most (0: no limit)
## (2026-11-26) The deck fight and the galleys' missiles (docs/design/sea.md "Weather on deck and for the galleys'
## missiles"): powder (s_ck_pw, s_tk_pw: the crew kit's arms, the troop kit's unit row m_gun) kills 100 / (100 + wx_rl)
## of the clear day's on deck and in the small arms, a powder missile reloads wx_rl % slower, every missile and the
## small arms hit 100 / (100 + wx_spr) as often, and a fire ship / fire canoe is not lit by her crew when not
## Wx.fire_ok. Derived at setup from the scenario and the hashed tiers: not hashed themselves.
var wx_spr: int = 0      # missile scatter, % more
var s_ck_pw := PackedInt32Array()    # 1: the ship's crew kit shoots powder (its arms name a pistol or a musket)
var s_tk_pw := PackedInt32Array()    # TK_MAX per ship: 1: the troop kit's volley is powder (no kit: muskets)
var s_rl := PackedInt32Array()       # 2 per ship: reload work left (ticks x 1000)
var s_grap := PackedInt32Array()
var s_boarder := PackedInt32Array()
var s_join := PackedInt32Array()     # (joint boarding) the first boarder whose melee this dugout joined, -1
var s_jw := PackedInt32Array()       # men a joiner put into the melee; a first boarder's men in it at the first join
var k_jl := PackedInt32Array()       # per melee with joiners: side-0 losses since the first join (charged at the end)
var k_dw := PackedInt32Array()       # per melee: the men of joiners dropped mid-melee (sunk, burnt: charged nothing)
var s_bd_t := PackedInt32Array()
var s_bd_wait := PackedInt32Array()
var s_by := PackedInt32Array()
var s_burn := PackedInt32Array()
var s_ground := PackedInt32Array()
var s_hit_t := PackedInt32Array()
var s_end_t := PackedInt32Array()
var s_kills := PackedInt32Array()
var s_blown := PackedInt32Array()
var s_flee_x := PackedInt32Array()
var s_flee_y := PackedInt32Array()
var s_ffl := PackedInt32Array()      # 1: she flees with her fleet (the flight rule), 0 not
var s_lit := PackedInt32Array()      # fire ship: tick she was lit (-1 not)
var s_aband := PackedInt32Array()    # fire ship: 1 once her crew took to the boat
var s_fsg := PackedInt32Array()      # fire ship: the ship she is grappled to (-1)
var s_fs_t := PackedInt32Array()     # ... since this tick
var s_av := PackedInt32Array()       # (collisions) giving way: the side she turned to (1 starboard, -1 port), 0 on her course
var s_avs := PackedInt32Array()      # ... her speed cap % while no heading is clear (0: none)
var s_touch := PackedInt32Array()    # ticks her hull has touched another's (not grappled); 0 apart
var s_tw := PackedInt32Array()       # ... the ship she touches
var s_douse := PackedInt32Array()    # 1: all hands fighting her fire (O_DOUSE; off by itself when it is out)
var s_ck_atk := PackedInt32Array()   # crew kit (deck melee): atk, def, shot %, range, volleys, reload
var s_ck_def := PackedInt32Array()
var s_ck_shot := PackedInt32Array()
var s_ck_rng := PackedInt32Array()
var s_ck_sh := PackedInt32Array()
var s_ck_rl := PackedInt32Array()
var s_cq := PackedInt32Array()       # captain's fighting % (a notorious captain more)
var s_tkp := PackedInt32Array()      # troop kits: TK_MAX x TKP per ship
# Deck melee slots, one per boarder ship s (k_*: n_units; k2_*: 2 per ship,
# side 0 the boarders, 1 the defenders; f_*: FIG figures per ship).
var k_on := PackedInt32Array()
var k_t0 := PackedInt32Array()
var k_w := PackedInt32Array()
var k_hb := PackedInt32Array()       # rows of the boarder's deck (rows 0..hb-1, the rail at hb)
var k_ht := PackedInt32Array()       # rows of the defender's deck (rows hb..hb+ht-1)
var k_ax0 := PackedInt32Array()      # first column and length of the boarder's deck
var k_la := PackedInt32Array()
var k_bx0 := PackedInt32Array()      # ... and the defender's
var k_lb := PackedInt32Array()
var k_step := PackedInt32Array()
var k2_mor := PackedInt32Array()
var k2_men0 := PackedInt32Array()
var k2_cap := PackedInt32Array()
var f_n := PackedInt32Array()        # men in the figure (0: none)
var f_side := PackedInt32Array()
var f_x := PackedInt32Array()
var f_y := PackedInt32Array()
var f_kind := PackedInt32Array()     # 0 crew, 1 soldiers, 2 the captain
var f_atk := PackedInt32Array()
var f_def := PackedInt32Array()
var f_shot := PackedInt32Array()
var f_rng := PackedInt32Array()
var f_sh := PackedInt32Array()       # volleys left
var f_rl := PackedInt32Array()
var f_ld := PackedInt32Array()       # ticks to reload (0: ready)
var f_hit := PackedInt32Array()      # view: tick it last struck or fired (not hashed)
# Galleys (R1; hashed when gal_on): the dash meter (1/10 s), the tick of her
# last ram, ticks to her next missile volley, 1: this melee was boarded by the corvus.
var s_dash := PackedInt32Array()
var s_ram_t := PackedInt32Array()
var s_msl := PackedInt32Array()
var s_cv_t := PackedInt32Array()     # tick her boarders were last thrown back (the corvus is hauled up)
var k_cv := PackedInt32Array()

# ---- rebuilt by setup() (not in snapshots) ----
var g_w := 0
var g_h := 0
var g := PackedByteArray()           # 0 sea, 1 shoal, 2 land

# ---- view events and statistics (snapshotted, not hashed) ----
const EV_CAP := 256
const EV_BROADSIDE := 0   # a: ship, b: side (0 port / 1 starboard), c: target, d: hits, e: shot
const EV_BLAST := 1       # a: ship
const EV_GRAPPLE := 2     # a: boarder, c: target
const EV_TAKEN := 3       # a: captor (-1 struck at the end), c: prize
const EV_STRIKE := 4      # a: ship
const EV_SINK := 5        # a: ship
const EV_REPELLED := 6    # a: boarder, c: target
const EV_FIRE := 7        # a: ship
const EV_GROUND := 8      # a: ship
const EV_FLED := 9        # a: ship
const EV_DECK_SHOT := 10  # a: boarder (the melee), b: figure, c: target figure
const EV_CAPTAIN := 11    # a: boarder (the melee), b: side whose captain fell
const EV_LIT := 12        # a: fire ship
const EV_ABANDON := 13    # a: fire ship (her crew take to the boat)
const EV_FS_CONTACT := 14 # a: fire ship, c: the ship she grapples and sets alight
const EV_DECK_END := 15   # a: boarder, c: target, d: 1 taken / 2 thrown back / 3 both spent
const EV_RAM := 16        # a: rammer, b: 0 a blow / 1 on the beam / 2 bow to bow, c: struck, d: hull lost, e: closing speed
const EV_MISSILE := 17    # a: galley, c: target, d: men killed
const EV_SMALL_ARMS := 18 # (2026-11-16) a: tall ship, c: the low craft under her guns, d: men killed
# (EV_GRAPPLE's b is 1 when the corvus dropped.)
var ev_n := 0
var ev_t := PackedInt32Array()
var ev_k := PackedInt32Array()
var ev_a := PackedInt32Array()
var ev_b := PackedInt32Array()
var ev_c := PackedInt32Array()
var ev_d := PackedInt32Array()
var ev_e := PackedInt32Array()
var stats := {"broadsides": 0, "hits": 0, "rakes": 0, "boardings": 0, "captured": 0, "repelled": 0, "struck": 0,
	"sunk": 0, "fires": 0, "blown": 0, "grounded": 0, "fled": 0, "chain": 0, "grape": 0,
	"deck_fights": 0, "deck_taken": 0, "deck_repelled": 0, "deck_spent": 0, "deck_shots": 0, "deck_ticks": 0,
	"captains_fallen": 0, "fireships": 0, "fire_contacts": 0, "fs_spread": 0, "fire_sunk": 0, "fire_out": 0,
	"douse": 0, "douse_out": 0, "joins": 0, "small_arms": 0, "small_arms_men": 0}


# ------------------------------------------------------------------ setup ---

## Bearing in degrees (0 north, 90 east, clockwise) to a sim angle.
static func bearing_to_angle(deg: int) -> int:
	return (deg * FM.ANGLE_FULL / 360 - FM.ANGLE_QUARTER) & FM.ANGLE_MASK


## Sim angle to a bearing in degrees.
static func angle_to_bearing(a: int) -> int:
	return (((a + FM.ANGLE_QUARTER) & FM.ANGLE_MASK) * 360 / FM.ANGLE_FULL) % 360


## Scenario: {"sea": 1, "width_m", "height_m", "wind_deg" (bearing the wind
## blows from), "wind_str" 0-100, "ai_sides" [0|1, 0|1], "time_limit" (s),
## "deck" 0|1 (1: boardings wait for an outside melee, O_DECK), "land": {"kind": 0 open / 1 island / 2 coast, "dirs" (coast:
## bit i for land toward angle i * 128, 0 east, 2 south, 4 west, 6 north),
## "mseed", optional island "ix", "iy", "ir" metres}, "layout": "ns" | "we" |
## "gauge0" | "gauge1" (where the fleets start when ships have no x / y),
## "units": [{"side", "t" (ship key), optional "x", "y" (m), "head"
## (bearing), "hull", "crew", "rig" (% of the row), "q" (gunnery %), "bq"
## (boarding %), "troops" (men), "mor", "ck" (crew kit: a key of
## ST.DECK_CREWS, the faction), "tk" (the troops by unit type: [[unit key,
## % of the troops], ...], at most TK_MAX), "cq" (the captain's fighting
## %)}]}.
func setup(scn: Dictionary, p_seed: int) -> void:
	seed_value = p_seed
	rng_state = (p_seed * 2654435761 + 12345) & 0x7FFFFFFF
	if rng_state == 0:
		rng_state = 1
	field_w = clampi(int(scn.get("width_m", FIELD_W)), 600, 6000)
	field_h = clampi(int(scn.get("height_m", FIELD_H)), 600, 6000)
	time_limit = int(scn.get("time_limit", TIME_LIMIT / 10)) * 10
	w_base = bearing_to_angle(int(scn.get("wind_deg", 90)))
	w_from = w_base
	w_goal = w_base
	w_str = clampi(int(scn.get("wind_str", 80)), 10, 100)
	deck_on = 1 if int(scn.get("deck", 0)) != 0 else 0
	wx_t = Wx.tiers(str(scn.get("weather", "")))
	wx_on = 1 if Wx.any(wx_t) else 0
	wx_rl = Wx.reload_pct(wx_t)
	wx_sight = Wx.sight_m(wx_t)
	wx_spr = Wx.spread_pct(wx_t)
	var ai: Array = scn.get("ai_sides", [0, 1])
	ai_sides = PackedInt32Array([int(ai[0]), int(ai[1])])
	var sk: Array = scn.get("ai_skill", [AVERAGE, AVERAGE])
	ai_skill = PackedInt32Array([clampi(int(sk[0]), EASY, SKILLED), clampi(int(sk[1]), EASY, SKILLED)])
	fl_on = PackedInt32Array([0, 0])
	fl_t = PackedInt32Array([-1, -1])
	fl_far = PackedInt32Array([-1, -1])
	fl_hist.resize(2 * FL_HIST)
	fl_hist.fill(0)
	gal_on = 0
	_make_land(scn.get("land", {}))
	var units: Array = scn.get("units", [])
	n_units = units.size()
	for nm in SHIP_ARRAYS:
		var arr := PackedInt32Array()
		arr.resize(n_units)
		arr.fill(0)
		set(nm, arr)
	s_ld.resize(n_units * 2)
	s_ld.fill(0)
	s_rl.resize(n_units * 2)
	s_rl.fill(0)
	for nm in DECK2_ARRAYS:
		var a2 := PackedInt32Array()
		a2.resize(n_units * 2)
		a2.fill(0)
		set(nm, a2)
	for nm in FIG_ARRAYS:
		var a3 := PackedInt32Array()
		a3.resize(n_units * FIG)
		a3.fill(0)
		set(nm, a3)
	f_hit.resize(n_units * FIG)
	f_hit.fill(-100)
	for nm in GAL_ARRAYS:
		var a4 := PackedInt32Array()
		a4.resize(n_units)
		a4.fill(0)
		set(nm, a4)
	s_tkp.resize(n_units * TK_MAX * TKP)
	s_tkp.fill(0)
	s_ck_pw.resize(n_units)
	s_ck_pw.fill(0)
	s_tk_pw.resize(n_units * TK_MAX)
	s_tk_pw.fill(0)
	u_hand.resize(n_units)
	u_hand.fill(-1)
	u_pack.resize(n_units)
	u_pack.fill(-1)
	u_char.resize(n_units)
	u_char.fill(0)
	for s in n_units:
		var d: Dictionary = units[s]
		var ty := maxi(ST.index_of(str(d.get("t", "frigate"))), 0)
		s_type[s] = ty
		u_side[s] = clampi(int(d.get("side", 0)), 0, 1)
		u_state[s] = S_SAIL
		s_hull0[s] = ST.stat(ty, "hull")
		s_hull[s] = maxi(s_hull0[s] * clampi(int(d.get("hull", 100)), 1, 100) / 100, 1)
		s_crew0[s] = ST.stat(ty, "crew")
		s_crew[s] = maxi(s_crew0[s] * clampi(int(d.get("crew", 100)), 1, 100) / 100, 1)
		s_rig0[s] = maxi(ST.stat(ty, "rig"), 1)
		s_rig[s] = s_rig0[s] * clampi(int(d.get("rig", 100)), 0, 100) / 100
		s_troops[s] = maxi(int(d.get("troops", 0)), 0) + ST.stat(ty, "marines")
		s_q[s] = clampi(int(d.get("q", 100)), 40, 160)
		s_bq[s] = clampi(int(d.get("bq", ST.stat(ty, "board"))), 40, 200)
		s_mor[s] = clampi(int(d.get("mor", 100)), 20, 150)
		s_sail[s] = 2
		s_fire[s] = 1
		s_tgt[s] = -1
		s_grap[s] = -1
		s_join[s] = -1
		s_by[s] = -1
		s_end_t[s] = -1
		s_want[s] = -1
		s_hit_t[s] = -1000
		s_flee_x[s] = -1
		s_tw[s] = -1
		s_flee_y[s] = -1
		s_lit[s] = -1
		s_fsg[s] = -1
		s_ram_t[s] = -1000
		s_cv_t[s] = -1000
		s_dash[s] = ST.stat(ty, "dash") * 10
		if ST.stat(ty, "dash") > 0:
			s_sail[s] = 1  # (a galley cruises)
		if ST.is_galley(ty) or ST.stat(ty, "ram") > 0 or ST.stat(ty, "corvus") > 0 or ST.stat(ty, "dash") > 0:
			gal_on = 1
		_setup_kits(s, d)
		if d.has("x") and d.has("y"):
			s_x[s] = int(d["x"]) * U
			s_y[s] = int(d["y"]) * U
		else:
			s_x[s] = -1
		var hd := bearing_to_angle(int(d.get("head", 0)))
		s_h16[s] = hd * 16
		s_spd[s] = _vmax(s) * 55 / 100  # under way when it begins
	s_rank.resize(n_units)
	var nk := [0, 0]
	for s in n_units:
		s_rank[s] = int(nk[u_side[s]])
		nk[u_side[s]] = s_rank[s] + 1
	_order_ships()
	_layout(str(scn.get("layout", "ns")), units)
	for s in n_units:
		s_want[s] = heading(s)
	_setup_deploy(scn)
	fl_s0 = PackedInt32Array([_fl_strength(0), _fl_strength(1)])
	_lt_setup()
	ev_t.resize(EV_CAP)
	ev_k.resize(EV_CAP)
	ev_a.resize(EV_CAP)
	ev_b.resize(EV_CAP)
	ev_c.resize(EV_CAP)
	ev_d.resize(EV_CAP)
	ev_e.resize(EV_CAP)


const SHIP_ARRAYS: Array[String] = ["u_side", "u_state", "s_type", "s_x", "s_y", "s_h16", "s_want", "s_spd",
	"s_sail", "s_hull", "s_hull0", "s_crew", "s_crew0", "s_rig", "s_rig0", "s_troops", "s_q", "s_bq", "s_mor", "s_mode",
	"s_tx", "s_ty", "s_tgt", "s_fire", "s_shot", "s_grap", "s_boarder", "s_join", "s_jw", "k_jl", "k_dw", "s_bd_t", "s_bd_wait", "s_by", "s_burn",
	"s_ground", "s_hit_t", "s_end_t", "s_kills", "s_blown", "s_flee_x", "s_flee_y", "s_ffl",
	"s_lit", "s_aband", "s_fsg", "s_fs_t", "s_douse", "s_av", "s_avs", "s_touch", "s_tw", "s_ck_atk", "s_ck_def", "s_ck_shot", "s_ck_rng", "s_ck_sh", "s_ck_rl", "s_cq",
	"k_on", "k_t0", "k_w", "k_hb", "k_ht", "k_ax0", "k_la", "k_bx0", "k_lb", "k_step"]
const DECK2_ARRAYS: Array[String] = ["k2_mor", "k2_men0", "k2_cap"]
const GAL_ARRAYS: Array[String] = ["s_dash", "s_ram_t", "s_msl", "s_cv_t", "k_cv"]
const FIG_ARRAYS: Array[String] = ["f_n", "f_side", "f_x", "f_y", "f_kind", "f_atk", "f_def", "f_shot", "f_rng", "f_sh",
	"f_rl", "f_ld"]


## The crew kit and the troops' kits of ship s from its scenario entry d.
func _setup_kits(s: int, d: Dictionary) -> void:
	var ck := ST.deck_crew(str(d.get("ck", "navy")))
	s_ck_atk[s] = int(ck["atk"])
	s_ck_def[s] = int(ck["def"])
	s_ck_shot[s] = int(ck["shot"])
	s_ck_rng[s] = int(ck["rng"])
	s_ck_sh[s] = int(ck["shots"])
	s_ck_rl[s] = int(ck["rl"])
	var arms := str(ck.get("arms", ""))
	s_ck_pw[s] = 1 if arms.contains("pistol") or arms.contains("musket") else 0
	s_cq[s] = clampi(int(d.get("cq", 100)), 50, 250)
	var tk: Array = d.get("tk", []) if d.get("tk") is Array else []
	var k := 0
	for e in tk:
		if k >= TK_MAX or not (e is Array) or (e as Array).size() < 2:
			continue
		var ty := UT.index_of(str(e[0]))
		var pct := clampi(int(e[1]), 0, 100)
		if pct <= 0:
			continue
		var b := (s * TK_MAX + k) * TKP
		s_tkp[b] = pct
		s_tk_pw[s * TK_MAX + k] = 1 if ty < 0 or UT.stat(ty, "m_gun") != 0 else 0  # (no row: DECK_TROOPS, muskets)
		if ty < 0:
			s_tkp[b + 1] = int(ST.DECK_TROOPS["atk"])
			s_tkp[b + 2] = int(ST.DECK_TROOPS["def"])
			s_tkp[b + 3] = int(ST.DECK_TROOPS["shot"])
			s_tkp[b + 4] = int(ST.DECK_TROOPS["rng"])
			s_tkp[b + 5] = int(ST.DECK_TROOPS["shots"])
			s_tkp[b + 6] = int(ST.DECK_TROOPS["rl"])
		else:
			s_tkp[b + 1] = maxi(UT.stat(ty, "attack"), 5)
			s_tkp[b + 2] = maxi(UT.stat(ty, "defence") + UT.stat(ty, "armour") + UT.stat(ty, "shield") / 2, 5)
			var sh: Array = ST.DECK_UNIT_SHOT.get(UT.key_of(ty), ST.DECK_LINE_SHOT.get(UT.line_of(ty), [0, 0, 0, 0]))
			s_tkp[b + 3] = int(sh[0])
			s_tkp[b + 4] = int(sh[1])
			s_tkp[b + 5] = int(sh[2])
			s_tkp[b + 6] = int(sh[3])
		k += 1
	if k == 0 and ST.stat(s_type[s], "marines") > 0:
		# (R1) A galley's marines, no kit given: ST.DECK_MARINES.
		var b2 := s * TK_MAX * TKP
		var msh: Array = ST.DECK_LINE_SHOT.get(str(ST.DECK_MARINES["line"]), [0, 0, 0, 0])
		s_tkp[b2] = 100
		s_tkp[b2 + 1] = int(ST.DECK_MARINES["atk"])
		s_tkp[b2 + 2] = int(ST.DECK_MARINES["def"])
		s_tkp[b2 + 3] = int(msh[0])
		s_tkp[b2 + 4] = int(msh[1])
		s_tkp[b2 + 5] = int(msh[2])
		s_tkp[b2 + 6] = int(msh[3])


func is_tower(_u: int) -> bool:
	return false


## Ships without a position: each side in a line abreast at its end of the
## field (side 0 south / west / downwind, side 1 north / east / upwind for
## "gauge1"), facing the enemy or the nearest point of sail, clear of land.
## Sea room at the start: each fleet's line is shifted (toward the middle
## and / or along the line: the first of _start_shifts() that serves, the
## sideways sign by the seed) so that no shoal or land lies within
## START_CLEAR_M of it and the leeward fleet (the one 200 m or more farther
## downwind; placed first) has LEE_ROOM_M of clear water to leeward and on
## both beams, the fleets staying START_APART_M apart (else the shift with
## the least land in the way). Shoals still within START_CLEAR_M of a ship
## are then cleared to open water (setup rebuilds the grid the same way).
func _layout(kind: String, units: Array) -> void:
	var ax := 0
	var ay := FM.TRIG_ONE  # side 0 is toward +y (south)
	var half := (field_h / 2 - 260) * U
	if kind == "we":
		ax = -FM.TRIG_ONE
		ay = 0
		half = (field_w / 2 - 300) * U
	elif kind == "gauge0" or kind == "gauge1":
		# Along the wind: side g at the upwind end.
		var up := w_from
		if kind == "gauge1":
			up = (w_from + FM.ANGLE_HALF) & FM.ANGLE_MASK
		ax = FM.cos_a(up)
		ay = FM.sin_a(up)
		half = mini(field_w, field_h) / 2 * U - 280 * U
	dep_z = PackedInt32Array([ax, ay, START_APART_M / 2, ax, ay, START_APART_M / 2])
	var lists: Array = [[], []]
	for side in 2:
		for s in n_units:
			if u_side[s] == side and s_x[s] < 0:
				(lists[side] as Array).append(s)
	# The leeward fleet, by the two lines' places along the wind.
	var proj: Array[int] = [0, 0]
	for side in 2:
		var sgn := 1 if side == 0 else -1
		var bx := (sgn * ((ax * (half >> 6)) >> 6)) / U
		var by := (sgn * ((ay * (half >> 6)) >> 6)) / U
		proj[side] = (bx * FM.cos_a(w_from) + by * FM.sin_a(w_from)) >> 12
	var lee := -1
	if absi(proj[0] - proj[1]) >= 200:
		lee = 0 if proj[0] < proj[1] else 1
	var flip := 1 if seed_value % 2 == 0 else -1
	var order: Array[int] = [0, 1]
	if lee == 1:
		order = [1, 0]
	var done: Array[int] = []
	for side in order:
		var list: Array = lists[side]
		if list.is_empty():
			continue
		var shifts := _start_shifts()
		var best_k := 0
		var best_bad := 1 << 30
		for k in shifts.size():
			var sh: Array = shifts[k]
			_place_line(side, list, units, ax, ay, half, int(sh[0]), int(sh[1]) * flip)
			if not _apart(list, done):
				continue
			var bad := _start_bad(list, side == lee)
			if bad < best_bad:
				best_bad = bad
				best_k = k
			if bad == 0:
				break
		var bs: Array = shifts[best_k]
		_place_line(side, list, units, ax, ay, half, int(bs[0]), int(bs[1]) * flip)
		for s in list:
			done.append(s)
	_start_fix(done, ax, ay)
	# No shoal within START_CLEAR_M of a start line.
	var cleared := false
	var r := START_CLEAR_M / CELL_M
	for s in done:
		var gx0 := s_x[s] / (CELL_M * U)
		var gy0 := s_y[s] / (CELL_M * U)
		for gy in range(maxi(gy0 - r, 0), mini(gy0 + r + 1, g_h)):
			for gx in range(maxi(gx0 - r, 0), mini(gx0 + r + 1, g_w)):
				if (gx - gx0) * (gx - gx0) + (gy - gy0) * (gy - gy0) <= r * r and g[gy * g_w + gx] == 1:
					g[gy * g_w + gx] = 0
					cleared = true
	if cleared:
		_hash_land()


const START_APART_M := 600
const START_FRONT_PCT := 50      # (2026-11-12) a rank's frontage at most this % of the field across (else ranks in depth)
const START_GAP_PCT := 150       # ships in a rank this % of the longest hull apart ...
const START_GAP_M := 25          # ... plus this
const START_RANK_M := 50         # ranks the longest hull + this apart
const START_SIDE_M := 120        # no ship nearer an edge at the start
const START_LAND_M := 50         # no land or shoal this close (the probes of _clear_area)
const START_HULLS_PCT := 150     # no two ships nearer than this % of the longer hull


## The shifts tried for a start line, [toward the middle, along the line]
## in metres, the smallest moves first (up to 800 m in, 300 m along).
static func _start_shifts() -> Array:
	var out: Array = []
	for cost in range(0, 1101, 50):
		for du in range(0, 801, 100):
			for dc: int in [0, 150, -150, 300, -300]:
				if du + absi(dc) == cost:
					out.append([du, dc])
	return out


## The start rank of ship s's class (2026-11-12, the fleet formation): 0 the
## line (frigates, galleons, ships of the line, the big galleys), 1 the light
## ships (sloops, brigantines, the lembos), 2 the dugouts, fire ships and
## unarmed hulls (the corbita).
func _start_tier(s: int) -> int:
	var ty := s_type[s]
	if ST.stat(ty, "canoe") != 0 or ST.is_fire(ty) or (ST.stat(ty, "guns") == 0 and not ST.is_galley(ty)):
		return 2
	return 1 if ST.stat(ty, "len") < 30 else 0


## The ranks side `side`'s ships in `list` start in: an Array of Arrays of
## ships, the front rank first, by class (_start_tier: the line in front,
## the light ships behind it, the dugouts and fire ships at the back; one
## rank, the line in the middle and the light ships on its wings, when the
## whole fleet fits), each rank at most START_FRONT_PCT % of the field's
## width across (`across`, metres) at START_GAP_PCT % of its longest hull
## (+ START_GAP_M) apart, wider when the depth would not fit in `room` m.
func _start_ranks(list: Array, across: int, room: int) -> Array:
	var tiers: Array = [[], [], []]
	for s: int in list:
		(tiers[_start_tier(s)] as Array).append(s)
	var front := across * START_FRONT_PCT / 100
	var ranks: Array = []
	while true:
		ranks = []
		var all_sp := _start_sp(list)
		if (list.size() - 1) * all_sp <= front:
			# One rank: the line in the middle, the lighter ships out on the wings.
			var row: Array = []
			for t in 3:
				for s: int in tiers[t]:
					if row.size() % 2 == 0:
						row.append(s)
					else:
						row.push_front(s)
			ranks.append(row)
		else:
			for t in 3:
				var tl: Array = tiers[t]
				if tl.is_empty():
					continue
				var sp := _start_sp(tl)
				var cap := maxi(front / sp + 1, 1)
				var nr := (tl.size() + cap - 1) / cap
				var per := (tl.size() + nr - 1) / nr
				var k := 0
				while k < tl.size():
					ranks.append(tl.slice(k, mini(k + per, tl.size())))
					k += per
		if _start_depth(ranks) <= room or front >= across - 2 * START_SIDE_M:
			break
		front = mini(front + across / 10, across - 2 * START_SIDE_M)
	return ranks


## Metres between neighbours in a rank of the ships in `l`.
func _start_sp(l: Array) -> int:
	var mx := 0
	for s: int in l:
		mx = maxi(mx, ST.stat(s_type[s], "len"))
	return mx * START_GAP_PCT / 100 + START_GAP_M


## Metres from the front rank to the rear one.
func _start_depth(ranks: Array) -> int:
	var d := 0
	for r in range(1, ranks.size()):
		d += _rank_gap(ranks[r - 1], ranks[r])
	return d


func _rank_gap(a: Array, b: Array) -> int:
	var mx := 0
	for s: int in a + b:
		mx = maxi(mx, ST.stat(s_type[s], "len"))
	return mx + START_RANK_M


## Side `side`'s ships in `list` in fleet formation (_start_ranks) at its end
## of the layout axis (ax, ay), the rear rank `half` from the middle (farther
## back, to START_SIDE_M from the edge, when the ranks need the room; the front
## rank no nearer the middle than START_APART_M / 2), moved du m toward the
## middle and dc m along the line; every other rank staggered by half a
## place; each facing the enemy (or her scenario heading). The places are
## the formation's own: _start_fix moves the ships on land, on a shoal or too
## close to another.
func _place_line(side: int, list: Array, units: Array, ax: int, ay: int, half: int, du: int, dc: int) -> void:
	var cx := field_w * U / 2
	var cy := field_h * U / 2
	var sgn := 1 if side == 0 else -1
	var across := mini(field_w, field_h)
	var along := across
	if absi(ax) >= absi(ay) * 2:
		across = field_h
		along = field_w
	elif absi(ay) >= absi(ax) * 2:
		across = field_w
		along = field_h
	# The rear rank where the old single line stood (`half`), or farther back (to START_SIDE_M from the edge) for a deep
	# fleet; the front rank no nearer the middle than START_APART_M / 2.
	var rear := half / U - du
	var max_rear := maxi(along / 2 - START_SIDE_M - du, rear)
	var room := maxi(max_rear - START_APART_M / 2, 0)
	var ranks := _start_ranks(list, across, room)
	var front := maxi(mini(rear, max_rear) - _start_depth(ranks), START_APART_M / 2)
	var face := FM.atan2_a(-sgn * ay, -sgn * ax)
	var dist := front
	for r in ranks.size():
		var row: Array = ranks[r]
		if r > 0:
			dist += _rank_gap(ranks[r - 1], row)
		var sp := _start_sp(row) if row.size() > 1 else 0
		var stag := (sp / 2) if r % 2 == 1 else 0
		var bx := cx + sgn * ((ax * (dist * U >> 6)) >> 6) + ((-ay * ((dc + stag) * U >> 6)) >> 6)
		var by := cy + sgn * ((ay * (dist * U >> 6)) >> 6) + ((ax * ((dc + stag) * U >> 6)) >> 6)
		for i in row.size():
			var s: int = row[i]
			var off := (i * 2 - (row.size() - 1)) * sp / 2 * U
			s_x[s] = clampi(bx + ((-ay * (off >> 6)) >> 6), START_SIDE_M * U, (field_w - START_SIDE_M) * U)
			s_y[s] = clampi(by + ((ax * (off >> 6)) >> 6), START_SIDE_M * U, (field_h - START_SIDE_M) * U)
			s_h16[s] = face * 16
			if (units[s] as Dictionary).has("head"):
				s_h16[s] = bearing_to_angle(int((units[s] as Dictionary)["head"])) * 16


## (2026-11-12) Every ship placed by the layout (`done`, in that order) on
## clear water: no land or shoal within START_LAND_M, START_SIDE_M inside the
## field, and no ship placed before her within START_HULLS_PCT % of the longer
## hull. One that is not is moved to the nearest place that is (rings of
## 20 m out to 1,600 m, 16 to 96 bearings, never nearer the middle line than
## START_APART_M / 2 on her own side; none: a hull apart instead): no ship on another, none pulled onto
## the far shore (the old pull toward the middle stacked them).
func _start_fix(done: Array, ax: int, ay: int) -> void:
	var ok: Array = []
	for s: int in done:
		if not _start_ok(s, s_x[s], s_y[s], ok, ax, ay, START_HULLS_PCT):
			# (Crowded by the shore: farther out, then a hull apart rather than a hull and a half.)
			var found := false
			for pct: int in [START_HULLS_PCT, 100]:
				for rr in range(1, 81):
					var nb := clampi(rr * 3, 16, 96)
					for k in nb:
						var a := (k * FM.ANGLE_FULL / nb + (rr % 2) * 512 / nb) & FM.ANGLE_MASK
						var px := s_x[s] + ((FM.cos_a(a) * rr * 20) >> 12) * U
						var py := s_y[s] + ((FM.sin_a(a) * rr * 20) >> 12) * U
						if _start_ok(s, px, py, ok, ax, ay, pct):
							s_x[s] = px
							s_y[s] = py
							found = true
							break
					if found:
						break
				if found:
					break
		ok.append(s)


func _start_ok(s: int, x: int, y: int, ok: Array, ax: int, ay: int, pct: int) -> bool:
	if x < START_SIDE_M * U or y < START_SIDE_M * U or x > (field_w - START_SIDE_M) * U or y > (field_h - START_SIDE_M) * U:
		return false
	# Her own side of the middle.
	var sgn := 1 if u_side[s] == 0 else -1
	var proj := (((x - field_w * U / 2) / U) * ax + ((y - field_h * U / 2) / U) * ay) >> 12
	if proj * sgn < START_APART_M / 2 - 50:
		return false
	if not _clear_area(x, y, START_LAND_M):
		return false
	var ls := ST.stat(s_type[s], "len")
	for o: int in ok:
		var lim := maxi(ls, ST.stat(s_type[o], "len")) * U * pct / 100
		var dx := s_x[o] - x
		var dy := s_y[o] - y
		if absi(dx) < lim and absi(dy) < lim and dx * dx + dy * dy < lim * lim:
			return false
	return true


## True if every ship in `list` is START_APART_M from every ship in `other`.
func _apart(list: Array, other: Array) -> bool:
	for s: int in list:
		for o: int in other:
			if FM.approx_len(s_x[s] - s_x[o], s_y[s] - s_y[o]) < START_APART_M * U:
				return false
	return true


## How much shoal and land lies in the way of a start line (0: none):
## samples every 40 m within START_CLEAR_M of each ship and, for the
## leeward fleet, along LEE_ROOM_M to leeward and on both beams.
func _start_bad(list: Array, leeward: bool) -> int:
	var bad := 0
	var r := START_CLEAR_M
	for s: int in list:
		var dy := -r
		while dy <= r:
			var dx := -r
			while dx <= r:
				if dx * dx + dy * dy <= r * r and _cell_at(s_x[s] + dx * U, s_y[s] + dy * U) != 0:
					bad += 1
				dx += 40
			dy += 40
		if leeward:
			for a: int in [(w_from + FM.ANGLE_HALF) & FM.ANGLE_MASK, (w_from + FM.ANGLE_QUARTER) & FM.ANGLE_MASK,
					(w_from - FM.ANGLE_QUARTER) & FM.ANGLE_MASK]:
				var m := 40
				while m <= LEE_ROOM_M:
					if _cell_at(s_x[s] + ((FM.cos_a(a) * m) >> 12) * U, s_y[s] + ((FM.sin_a(a) * m) >> 12) * U) != 0:
						bad += 1
					m += 40
	return bad


func _clear_area(x: int, y: int, r_m: int) -> bool:
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if _cell_at(x + dx * r_m * U, y + dy * r_m * U) != 0:
				return false
	return true


# ------------------------------------------------------------------- land ---

func _make_land(l: Dictionary) -> void:
	g_w = (field_w + CELL_M - 1) / CELL_M
	g_h = (field_h + CELL_M - 1) / CELL_M
	g = PackedByteArray()
	g.resize(g_w * g_h)
	g.fill(0)
	var kind := int(l.get("kind", 0))
	var ms := int(l.get("mseed", 1))
	var ph := PackedInt32Array()
	for k in 6:
		ms = (ms * 1103515245 + 12345) & 0x7FFFFFFF
		ph.append(ms % 1024)
	var cx := field_w / 2
	var cy := field_h / 2
	if kind == 2:
		var dirs := int(l.get("dirs", 0))
		for i in 8:
			if (dirs >> i) & 1 == 0:
				continue
			var a := i * 128
			var dx := FM.cos_a(a)
			var dy := FM.sin_a(a)
			# The edge in that direction (the corner for a diagonal), then the
			# coast that far in, ragged by the noise.
			var edge := (absi(dx) * cx + absi(dy) * cy) >> 12
			var depth := 300 if i % 2 == 0 else 380
			for gy in g_h:
				for gx in g_w:
					var mx := gx * CELL_M + CELL_M / 2
					var my := gy * CELL_M + CELL_M / 2
					var proj := ((mx - cx) * dx + (my - cy) * dy) >> 12
					var along := ((mx - cx) * -dy + (my - cy) * dx) >> 12
					var nz := (FM.sin_a(along * 3 + ph[0]) * 60 + FM.sin_a(along * 7 + ph[1]) * 28 +
						FM.sin_a(along * 17 + ph[2]) * 12) >> 12
					var lim := edge - depth + nz
					var c := gy * g_w + gx
					if proj > lim:
						g[c] = 2
					elif proj > lim - 55 and g[c] == 0:
						g[c] = 1
	if kind == 1 or l.has("ir"):
		var ix := int(l.get("ix", cx + (ph[3] - 512) * field_w / 4096))
		var iy := int(l.get("iy", cy + (ph[4] - 512) * field_h / 3000))
		var ir := int(l.get("ir", 90 + ph[5] % 100))
		for gy in g_h:
			for gx in g_w:
				var mx := gx * CELL_M + CELL_M / 2 - ix
				var my := gy * CELL_M + CELL_M / 2 - iy
				var d := FM.isqrt(mx * mx + my * my)
				var a := FM.atan2_a(my, mx)
				var nz := (FM.sin_a(a * 3 + ph[0]) * ir / 4 + FM.sin_a(a * 5 + ph[2]) * ir / 7) >> 12
				var c := gy * g_w + gx
				if d < ir + nz:
					g[c] = 2
				elif d < ir + nz + 45 and g[c] == 0:
					g[c] = 1
	_hash_land()


func _hash_land() -> void:
	var h := 5381
	for k in g.size():
		h = ((h * 33) ^ g[k]) & 0x7FFFFFFF
	ter_hash = h


func _cell_at(x: int, y: int) -> int:
	if x < 0 or y < 0:
		return 0
	var gx := x / (CELL_M * U)
	var gy := y / (CELL_M * U)
	if gx >= g_w or gy >= g_h:
		return 0
	return g[gy * g_w + gx]


## Land at (x, y) for ship s (a shoal stops deep-draught ships only).
func _blocked(s: int, x: int, y: int) -> bool:
	var v := _cell_at(x, y)
	return v == 2 or (v == 1 and ST.stat(s_type[s], "draft") != 0)


func land_at_m(x_m: int, y_m: int) -> int:
	return _cell_at(x_m * U, y_m * U)


# -------------------------------------------------------------------- rng ---

func _rand() -> int:
	var x := rng_state
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	rng_state = x
	return x


func _roll(n: int) -> int:
	if n <= 1:
		return 0
	return (_rand() & 0x7FFFFFFF) % n


# ----------------------------------------------------------------- orders ---

func queue_order(order: Dictionary) -> void:
	var o := {}
	for k in order:
		o[k] = int(order[k])
	if not o.has("player"):
		o["player"] = 0
	if not o.has("seq"):
		o["seq"] = _order_seq
		_order_seq += 1
	if not o.has("tick"):
		o["tick"] = tick
	pending_orders.append(o)


static func _order_less(a: Dictionary, b: Dictionary) -> bool:
	if int(a["tick"]) != int(b["tick"]):
		return int(a["tick"]) < int(b["tick"])
	if int(a["player"]) != int(b["player"]):
		return int(a["player"]) < int(b["player"])
	return int(a["seq"]) < int(b["seq"])


func _apply_orders() -> void:
	if pending_orders.is_empty():
		return
	var due: Array = []
	var rest: Array = []
	for o in pending_orders:
		if int(o["tick"]) <= tick:
			due.append(o)
		else:
			rest.append(o)
	if due.is_empty():
		return
	pending_orders = rest
	due.sort_custom(_order_less)
	for o in due:
		_order(o)


func _order(o: Dictionary) -> void:
	if int(o.get("type", 0)) == O_READY:
		if phase == PH_DEPLOY:
			dep_ready |= 1 << clampi(int(o.get("who", 0)), 0, 30)
		return
	var s := int(o.get("unit", -1))
	if s < 0 or s >= n_units:
		return
	var typ := int(o.get("type", 0))
	if typ == O_DECK:
		_deck_result(s, int(o.get("target", -1)), int(o.get("on", 0)), int(o.get("a", 0)), int(o.get("b", 0)))
		return
	if typ == O_PLACE:
		_place(s, int(o.get("x", 0)), int(o.get("y", 0)), int(o.get("facing", -1)))
		return
	if u_state[s] != S_SAIL or s_lit[s] >= 0:
		return  # (a lit fire ship goes where her helm is lashed)
	if ST.is_fire(s_type[s]) and (typ == O_TARGET or typ == O_BOARD):
		# A fire ship sent at an enemy: she sails at her and is lit close.
		var tf := int(o.get("target", -1))
		if tf >= 0 and tf < n_units and u_side[tf] != u_side[s] and u_state[tf] == S_SAIL and s_lit[tf] < 0:
			s_mode[s] = M_FIRE
			s_tgt[s] = tf
			s_sail[s] = 2
		return
	match typ:
		O_LIGHT:
			if ST.is_fire(s_type[s]) and _can_light():
				_light(s)
		O_DOUSE:
			_set_douse(s, int(o.get("on", 1)))
		O_SAIL:
			s_mode[s] = M_GOTO
			s_tx[s] = clampi(int(o.get("x", 0)), 0, field_w) * U
			s_ty[s] = clampi(int(o.get("y", 0)), 0, field_h) * U
		O_TARGET:
			var t := int(o.get("target", -1))
			if t >= 0 and t < n_units and u_side[t] != u_side[s] and u_state[t] == S_SAIL:
				s_mode[s] = M_ENGAGE
				s_tgt[s] = t
		O_HOLD:
			s_mode[s] = M_FREE
			s_tgt[s] = -1
		O_SAILS:
			s_sail[s] = clampi(int(o.get("on", 2)), 0, 2)
		O_FIRE:
			s_fire[s] = 1 if int(o.get("on", 1)) != 0 else 0
		O_SHOT:
			s_shot[s] = clampi(int(o.get("on", 0)), 0, 2)
		O_FLEE:
			s_mode[s] = M_FLEE
			s_flee_x[s] = -1
			s_sail[s] = 2
		O_BOARD:
			var t2 := int(o.get("target", -1))
			if t2 >= 0 and t2 < n_units and u_side[t2] != u_side[s] and (u_state[t2] == S_SAIL or u_state[t2] == S_STRUCK) \
					and s_lit[t2] < 0:
				s_mode[s] = M_BOARD
				s_tgt[s] = t2
		O_HEAD:
			s_mode[s] = M_HEAD
			s_tx[s] = int(o.get("facing", 0)) & FM.ANGLE_MASK


# ------------------------------------------------------------------- step ---

func step() -> void:
	if phase == PH_DEPLOY:
		_deploy_step()
		return
	_order_ships()
	_apply_orders()
	_wind()
	if tick % FL_EVERY == 0 and decided_tick < 0:
		_fleet_judge()
	for s in ordr:
		if (tick + _phase(s)) % 10 == 0 and ai_sides[u_side[s]] != 0 and u_state[s] == S_SAIL and decided_tick < 0:
			_think(s)
	for s in ordr:
		if (tick + _phase(s)) % 5 == 0 or s_want[s] < 0:
			_steer(s)
	for s in ordr:
		_move(s)
	if gal_on != 0:
		_stroke()
	_contacts()
	if tick % DECK_EVERY == 0:
		_decks()
	_gunnery()
	if tick % ST.SMALL_ARMS_TICKS == 0 and decided_tick < 0:
		_small_arms()
	if gal_on != 0:
		_missiles()
	if tick % 10 == 0:
		_fires()
		_morale()
	_decide()
	tick += 1


## (2026-11-26, the index-order edge; docs/design/sea.md "The index-order edge (as built, 2026-11-26)") The order
## the ships act in this tick: by their place in their own side's list (s_rank), the two sides' ships of a place
## together, the side going first by _first_side() (a hash of the tick and the seed: neither side holds it). Every
## rule that runs over the ships (thinking, steering, moving, contacts, boarding claims, broadsides landing, fires,
## morale) runs in this order, so a battle plays the same whichever side's ships the scenario lists first, and the
## RNG is drawn in the same order too.
static var dbg_off := 0   # (measuring only, never set in play: bit 1 index order, 2 index-staggered thinking and
                          # steering, 4 strikes one by one, 8 contact pushes one by one, 16 fleets judged side 0 first)
static var dbg_side := 0  # (measuring only, never set in play; docs/design/sea.md "The side edge of the reflected start":
                          # bit 1 the ram set-up's tie to the target's starboard, 2 a turn nearly astern to starboard,
                          # 4 the rule of the road (head on to starboard; crossing, the one with the other to starboard))


func _order_ships() -> void:
	ordr.resize(n_units)
	if dbg_off & 1 != 0:
		for s in n_units:
			ordr[s] = s
		return
	var lists: Array = [[], []]
	for s in n_units:
		(lists[u_side[s]] as Array).append(s)
	var f := _first_side()
	var k := 0
	for r in maxi((lists[0] as Array).size(), (lists[1] as Array).size()):
		for j in 2:
			var l: Array = lists[f ^ j]
			if r < l.size():
				ordr[k] = int(l[r])
				k += 1


## The side that goes first this tick: a hash bit of the tick and the seed.
func _first_side() -> int:
	var x := (tick + 1) * 0x9E3779B1 + seed_value * 0x85EBCA6B
	x ^= x >> 15
	return (x >> 7) & 1


## A hash bit of the tick and the seed (another bit than _first_side()'s): a tie broken by it favours neither side
## nor either hand.
func _tie_bit() -> int:
	var x := (tick + 1) * 0x9E3779B1 + seed_value * 0x85EBCA6B
	x ^= x >> 15
	return (x >> 11) & 1


## (2026-11-26, the side edge) Which side of the line through (px, py) on heading h ship s should take when nothing
## else chooses: away from the nearest other hull under way (within NEAR_HAND_M), else toward the field's middle,
## else by _tie_bit(). 1: the line's starboard side (the right of heading h), -1: port. A rule of the geometry,
## never of the hand: the mirror image of a battle makes the mirror-image choice.
const NEAR_HAND_M := 400
func _free_hand(s: int, px: int, py: int, h: int) -> int:
	var ch := FM.cos_a(h)
	var sh := FM.sin_a(h)
	var best := -1
	var bd := NEAR_HAND_M * U
	for o in ordr:
		if o == s or u_state[o] != S_SAIL:
			continue
		var d := FM.approx_len(s_x[o] - s_x[s], s_y[o] - s_y[s])
		if d < bd:
			bd = d
			best = o
	if best >= 0:
		var a := ((s_y[best] - py) / U) * ch - ((s_x[best] - px) / U) * sh
		if a != 0:
			return -1 if a > 0 else 1
	var m := ((field_h * U / 2 - py) / U) * ch - ((field_w * U / 2 - px) / U) * sh
	if m != 0:
		return 1 if m > 0 else -1
	return 1 if _tie_bit() != 0 else -1


## The side of ship o's keel line the point (x, y) lies on: 1 starboard, -1 port; on the line (dead ahead or astern),
## _free_hand's side (2026-11-26, the side edge: was starboard).
func _beam_of(o: int, x: int, y: int) -> int:
	var h := heading(o)
	var c := ((y - s_y[o]) / U) * FM.cos_a(h) - ((x - s_x[o]) / U) * FM.sin_a(h)
	if c != 0:
		return 1 if c > 0 else -1
	return _free_hand(o, s_x[o], s_y[o], h)


## Ship s's place in the thinking and steering cycles: her place in her side's list (both sides' first ships think
## on the same tick).
func _phase(s: int) -> int:
	return s if dbg_off & 2 != 0 else s_rank[s]


func _wind() -> void:
	if tick > 0 and tick % WIND_EVERY == 0:
		var d := _roll(61) - 30
		w_goal = (w_base + clampi(FM.angle_diff(w_base, w_goal) + d, -WIND_SPAN, WIND_SPAN)) & FM.ANGLE_MASK
	if tick % 4 == 0 and w_from != w_goal:
		w_from = (w_from + (1 if FM.angle_diff(w_from, w_goal) > 0 else -1)) & FM.ANGLE_MASK


## v / 4096 to the nearest whole, a half away from zero: the same size either way (2026-11-26, the side edge: `>> 12`
## rounds down, so a ship's way north or west came out a unit a tick longer than the same way south or east).
static func _r12(v: int) -> int:
	return (v + 2048) >> 12 if v >= 0 else -((-v + 2048) >> 12)


## Her heading in angle units: s_h16 (sixteenths) to the nearest unit, a half to the even one (2026-11-26, the side
## edge: rounded down, a turn to port read half a unit farther round than the same turn to starboard).
func heading(s: int) -> int:
	var h16 := s_h16[s]
	var q := h16 >> 4
	var r := h16 & 15
	if r > 8 or (r == 8 and q & 1 == 1):
		q += 1
	return q & FM.ANGLE_MASK


func _vmax(s: int) -> int:
	return ST.stat(s_type[s], "vmax") * U / 100


## Angle off the wind of heading h (0: head to wind, 512: dead downwind).
func off_wind(h: int) -> int:
	return absi(FM.angle_diff(h, w_from))


## Drive % on heading h for ship s (the points of sail, sailing without
## tacking): DRIVE_UP dead upwind rising to DRIVE_CLOSE close-hauled
## (DRIVE_CLOSE_A off the wind), to 100 on the beam, 100 down to dead
## downwind. Rowed ships: 100 on every heading.
func drive(s: int, h: int) -> int:
	if ST.stat(s_type[s], "oars") != 0:
		return 100
	var off := off_wind(h)
	if off < DRIVE_CLOSE_A:
		return DRIVE_UP + off * (DRIVE_CLOSE - DRIVE_UP) / DRIVE_CLOSE_A
	if off < DRIVE_REACH_A:
		return DRIVE_CLOSE + (off - DRIVE_CLOSE_A) * (100 - DRIVE_CLOSE) / (DRIVE_REACH_A - DRIVE_CLOSE_A)
	return 100


func target_speed(s: int) -> int:
	if u_state[s] != S_SAIL or s_grap[s] >= 0:
		return 0
	var ty := s_type[s]
	var pct := int(SAIL_PCT[s_sail[s]])
	if ST.stat(ty, "dash") > 0:
		# (R1) The stroke: rest, cruise, ramming speed while the meter lasts; backing water after a ram.
		if tick - s_ram_t[s] < RAM_BACK:
			return 0
		pct = 0 if s_sail[s] == 0 else (100 if s_sail[s] == 2 and s_dash[s] > 0 else CRUISE_PCT)
	var v := _vmax(s) * drive(s, heading(s)) / 100 * pct / 100
	if ST.stat(ty, "oars") != 0:
		v = v * (300 + 700 * s_crew[s] / maxi(s_crew0[s], 1)) / 1000
	else:
		v = v * (250 + 750 * s_rig[s] / s_rig0[s]) / 1000
		v = v * mini(450 + w_str * 7, 1100) / 1000
	if s_avs[s] > 0:
		v = v * s_avs[s] / 100  # (collisions: no clear heading, she shortens sail)
	var hp := s_hull[s] * 100 / s_hull0[s]
	if hp < 50 and s_lit[s] < 0:
		v = v * (50 + hp) / 100  # (a blazing fire ship runs on till she goes)
	return v


# ------------------------------------------------------------- navigation ---

## The heading ship s steers for a point: straight there, on any heading.
func _course(s: int, tx: int, ty: int) -> int:
	return FM.atan2_a(ty - s_y[s], tx - s_x[s])


## Clear water along heading h for `dist` metres (probes every 40 m) and
## inside the field (EDGE_M from the edges unless `edge_ok`).
func _probe_clear(s: int, h: int, dist: int, edge_ok: bool) -> bool:
	return _clear_run(s, h, dist, edge_ok) >= dist


## Metres of clear water (0 .. dist, in 40 m steps) ship s has ahead on
## heading h: a lane her beam wide plus a margin either side, free of land
## (and of shoals for a deep ship) and inside the field (EDGE_M from the
## edges, heading outward, unless `edge_ok`).
func _clear_run(s: int, h: int, dist: int, edge_ok: bool) -> int:
	var cs := FM.cos_a(h)
	var sn := FM.sin_a(h)
	var w := ST.stat(s_type[s], "beam") / 2 + 12
	var wx := _r12(-sn * w) * U
	var wy := _r12(cs * w) * U
	var m := 40
	while m <= dist:
		var x := s_x[s] + _r12(cs * m) * U
		var y := s_y[s] + _r12(sn * m) * U
		if _blocked(s, x, y) or _blocked(s, x + wx, y + wy) or _blocked(s, x - wx, y - wy):
			return m - 40
		if not edge_ok and (x < EDGE_M * U or y < EDGE_M * U or x > (field_w - EDGE_M) * U or y > (field_h - EDGE_M) * U) \
				and _outward(s, h):
			return m - 40
		m += 40
	return dist


func _outward(s: int, h: int) -> bool:
	var cx := field_w * U / 2 - s_x[s]
	var cy := field_h * U / 2 - s_y[s]
	var to_c := FM.atan2_a(cy, cx)
	return absi(FM.angle_diff(h, to_c)) > 256


## Heading h, or the nearest one (in 20 degree steps either way) with clear
## water ahead that ship s can sail.
func _avoid(s: int, h: int, edge_ok: bool) -> int:
	var reach := 120 + ST.stat(s_type[s], "len") * 2
	if _probe_clear(s, h, reach, edge_ok):
		return h
	# (The side she is already turning to first: no swinging either side of
	# an island.)
	var d0 := FM.angle_diff(h, heading(s))
	var first := 1 if d0 > 0 else -1
	if d0 == 0 or d0 == -FM.ANGLE_HALF:
		# (2026-11-26, the side edge) Blocked dead ahead: first to the side with more clear water (was starboard).
		var rp := _clear_run(s, (h + 57) & FM.ANGLE_MASK, reach, edge_ok)
		var rm := _clear_run(s, (h - 57) & FM.ANGLE_MASK, reach, edge_ok)
		first = 1 if rp > rm else (-1 if rm > rp else _free_hand(s, s_x[s], s_y[s], h))
	for k in range(1, 9):
		for sg: int in [first, -first]:
			var c := (h + sg * k * 57) & FM.ANGLE_MASK
			if _probe_clear(s, c, reach, edge_ok):
				return c
	return h


func _steer(s: int) -> void:
	if u_state[s] != S_SAIL:
		s_want[s] = heading(s)
		return
	if s_grap[s] >= 0:
		s_want[s] = heading(s)
		return
	var h := heading(s)
	var want := h
	var edge_ok := false
	match s_mode[s]:
		M_FREE:
			want = h
		M_HEAD:
			want = s_tx[s]
		M_GOTO:
			var dx := s_tx[s] - s_x[s]
			var dy := s_ty[s] - s_y[s]
			var dg := FM.approx_len(dx, dy)
			if dg < 35 * U or (dg < _turn_r(s) * U and absi(FM.angle_diff(h, FM.atan2_a(dy, dx))) > FM.ANGLE_QUARTER):
				s_mode[s] = M_FREE
			else:
				want = _course(s, s_tx[s], s_ty[s])
		M_ENGAGE:
			var t := s_tgt[s]
			if t < 0 or u_state[t] != S_SAIL:
				s_mode[s] = M_FREE
				s_tgt[s] = -1
			else:
				want = _engage_heading(s, t)
		M_BOARD:
			var t2 := s_tgt[s]
			if t2 < 0 or not (u_state[t2] == S_SAIL or u_state[t2] == S_STRUCK) or (s_grap[t2] >= 0 and _join_of(s, t2) < 0) \
					or s_lit[t2] >= 0:
				s_mode[s] = M_FREE
				s_tgt[s] = -1
			else:
				want = _board_heading(s, t2)
		M_FLEE:
			edge_ok = true
			if s_flee_x[s] < 0 or tick % 50 == 0:
				if s_ffl[s] != 0:
					_escape_goal(s)
				else:
					_flee_goal(s)
			want = _course(s, s_flee_x[s], s_flee_y[s])
		M_FIRE:
			want = _fire_heading(s)
	want = _avoid(s, want, edge_ok)
	want = _give_way(s, want, edge_ok)
	s_want[s] = want


# ------------------------------------------------------------- collisions ---
# (2026-11-12) Every ship under way looks AV_T ticks ahead on the heading she
# wants for hulls she would pass closer than the clearance (AV_CLR_PCT % of
# the two lengths + AV_CLR_M; the closest point of approach of the two
# straight runs, she on her wanted heading, the other as she sails). Who
# gives way (_gives_way): a ship that is stopped,
# grappled, struck or aground is kept clear of by everyone; head on both
# give way; the overtaking ship keeps clear (abreast, both); crossing, the
# ship that would come to the crossing later gives way (the other stands on,
# unless they would touch within 4 s; at the same time, both). (2026-11-26,
# the side edge: no rule of the hand. The rule of the road, head on both to
# starboard and crossing the ship with the other on her starboard side
# giving way, made the mirror image of a battle play otherwise, and a
# reflected start, which every layout is, gave one fleet the edge.) The ship
# giving way takes the nearest heading (AV_STEP steps, first away from the
# side the other lies on head on (dead ahead: _free_hand), toward it
# crossing, passing astern of her, else away from her) that is clear of every hull near her and of
# land; none: the clearest one, at AV_SLOW % of her speed. She goes back
# to her course only with AV_HYST_PCT % of the clearance (no weaving).
# Deliberate contact is never avoided: a ship's own boarding, fire ship or
# ram mark, a ship grappled to that mark, whoever is coming to board, burn
# or ram her, friends going alongside the same ship, and any enemy of a ram
# galley at ramming speed (she steers off nobody on a run); a lit fire ship
# and a ship hove to steer for nobody. The unstick rule spares only a
# boarding or a fire ship (_grip). Hulls touching
# for UNSTICK_TICKS (not grappled) bear away from each other (_contacts
# counts it).

## Ship s's deliberate contact with o (either way): her boarding / fire /
## ram mark, a ship grappled to that mark, or o coming for her.
func _meant(s: int, o: int) -> bool:
	if u_side[s] != u_side[o]:
		if (_rammer(s) and s_sail[s] == 2) or (_rammer(o) and s_sail[o] == 2 and s_tgt[o] == s):
			return true  # (a ram galley at ramming speed steers off no enemy; the ship she runs at does not dodge her)
	elif s_mode[s] == M_BOARD and s_mode[o] == M_BOARD and s_tgt[s] == s_tgt[o]:
		return true  # (two going alongside the same ship: they lie on her two sides)
	return _meant1(s, o) or _meant1(o, s)


func _rammer(s: int) -> bool:
	return ST.stat(s_type[s], "ram") > 0 and ST.is_galley(s_type[s])


func _meant1(s: int, o: int) -> bool:
	var t := s_tgt[s]
	if t < 0:
		return false
	var m := s_mode[s]
	if m == M_BOARD or m == M_FIRE or (m == M_ENGAGE and _rammer(s)):
		return t == o or s_grap[o] == t
	return false


## Ship s means to grapple or burn o (boarding, a fire ship): touching her is the point, not a jam (the unstick rule
## leaves it alone; a ram is a blow, so two hulls still touching after one are a jam).
func _grip(s: int, o: int) -> bool:
	return (s_mode[s] == M_BOARD or s_mode[s] == M_FIRE) and (s_tgt[s] == o or s_grap[o] == s_tgt[s])


## The clearance (m) between the hulls of s and o.
func _clr(s: int, o: int) -> int:
	return (ST.stat(s_type[s], "len") + ST.stat(s_type[o], "len")) * AV_CLR_PCT / 100 + AV_CLR_M


## Ship o's velocity in cm a tick (0 when she is not under way).
func _vel_cm(o: int) -> Vector2i:
	if u_state[o] != S_SAIL and u_state[o] != S_STRUCK:
		return Vector2i.ZERO
	var h := heading(o)
	return Vector2i(FM.cos_a(h) * s_spd[o] * 100 / (4096 * U), FM.sin_a(h) * s_spd[o] * 100 / (4096 * U))


## Ticks to the closest point of approach of s on heading h at speed v (U
## a tick) and o as she sails (-1 when they draw apart); its distance
## squared (cm2) left in _cpa_d2.
var _cpa_d2 := 0


func _cpa(s: int, h: int, v: int, o: int) -> int:
	var px := (s_x[o] - s_x[s]) * 100 / U
	var py := (s_y[o] - s_y[s]) * 100 / U
	var vo := _vel_cm(o)
	var vx := vo.x - FM.cos_a(h) * v * 100 / (4096 * U)
	var vy := vo.y - FM.sin_a(h) * v * 100 / (4096 * U)
	var pv := px * vx + py * vy
	if pv >= 0:
		_cpa_d2 = 0
		return -1
	var vv := maxi(vx * vx + vy * vy, 1)
	var t := mini(-pv / vv, AV_T)
	var cx := px + vx * t
	var cy := py + vy * t
	_cpa_d2 = cx * cx + cy * cy
	return t


## True if ship s keeps clear of o (o stands on): see the section's head.
func _gives_way(s: int, o: int) -> bool:
	if u_state[o] != S_SAIL or s_grap[o] >= 0 or s_spd[o] * 6 < _vmax(o) or s_lit[o] >= 0:
		return true
	var hs := heading(s)
	var ho := heading(o)
	var rb := FM.angle_diff(hs, FM.atan2_a(s_y[o] - s_y[s], s_x[o] - s_x[s]))     # o off her bow (+ starboard)
	var rb2 := FM.angle_diff(ho, FM.atan2_a(s_y[s] - s_y[o], s_x[s] - s_x[o]))    # she off o's bow
	if absi(rb) < 40 and absi(rb2) < 40:
		return true  # (head on: both)
	if absi(FM.angle_diff(hs, ho)) < 200:
		# Much the same way: the one astern (o ahead of her) keeps clear; abreast, both.
		if absi(rb) < 256 and absi(rb2) > 256:
			return true
		if absi(rb2) < 256 and absi(rb) > 256:
			return false
		if dbg_side & 4 == 0:
			return true
	if dbg_side & 4 != 0:
		return rb > 0 and rb < 330  # (measuring only: the old rule of the road)
	# Crossing: the one that comes to the crossing of the two courses later keeps clear (passes astern); the same
	# time, or courses that do not meet ahead of both, both.
	var cs := FM.cos_a(hs)
	var ss := FM.sin_a(hs)
	var co := FM.cos_a(ho)
	var so := FM.sin_a(ho)
	var dx := (s_x[o] - s_x[s]) / U
	var dy := (s_y[o] - s_y[s]) / U
	var den := cs * so - ss * co
	if den == 0:
		return true
	var a := dx * so - dy * co      # her way to the crossing x den
	var b := dx * ss - dy * cs      # o's way to the crossing x den
	if den < 0:
		den = -den
		a = -a
		b = -b
	if a < 0 or b < 0:
		return true
	var ta := a * maxi(s_spd[o], 1)
	var tb := b * maxi(s_spd[s], 1)
	return ta >= tb


## The heading ship s steers, `want` or one that keeps clear of the hulls
## near her (see the section's head); sets s_av, s_avs.
func _give_way(s: int, want: int, edge_ok: bool) -> int:
	s_avs[s] = 0
	if u_state[s] != S_SAIL or s_grap[s] >= 0 or s_fsg[s] >= 0 or s_lit[s] >= 0 or (s_sail[s] == 0 and s_spd[s] * 6 < _vmax(s)):
		s_av[s] = 0   # (hove to, or resting on her oars: she has no way to steer with)
		return want
	var reach := 120 + ST.stat(s_type[s], "len") * 2
	if s_touch[s] >= UNSTICK_TICKS and s_tw[s] >= 0 and not _grip(s, s_tw[s]) and not _grip(s_tw[s], s):
		# Stuck against another hull: bear away, within 56 degrees of straight away from her.
		var o0 := s_tw[s]
		var away := FM.atan2_a(s_y[s] - s_y[o0], s_x[s] - s_x[o0])
		var c0 := (away + clampi(FM.angle_diff(away, want), -160, 160)) & FM.ANGLE_MASK
		return _avoid(s, c0, edge_ok)
	var v := maxi(s_spd[s], _vmax(s) / 3)
	var near: Array[int] = []
	var fac := AV_HYST_PCT if s_av[s] != 0 else 100
	var hard := false   # a ship she must keep clear of is in the way of `want`
	var pref := 0
	var first_t := AV_T + 1
	var vmx := (v + 1200) * AV_T / U + 80
	for o in ordr:
		if o == s or u_state[o] == S_SUNK or u_state[o] == S_FLED:
			continue
		var dx := absi(s_x[o] - s_x[s]) / U
		var dy := absi(s_y[o] - s_y[s]) / U
		if dx > vmx or dy > vmx or _meant(s, o):
			continue
		near.append(o)
		var t := _cpa(s, want, v, o)
		if t < 0:
			continue
		var d2 := _cpa_d2
		var c := _clr(s, o) * 100 * fac / 100
		if d2 >= c * c:
			continue
		var gw := _gives_way(s, o) or (t < 40 and d2 * 4 < c * c)
		if gw and t < first_t:
			first_t = t
			hard = true
			var rb := FM.angle_diff(heading(s), FM.atan2_a(s_y[o] - s_y[s], s_x[o] - s_x[s]))
			if dbg_side & 4 != 0:
				# (measuring only: the old rule of the road)
				if absi(rb) < 40 or (rb > 0 and rb < 330 and absi(FM.angle_diff(heading(s), heading(o))) >= 200):
					pref = 1
				else:
					pref = -1 if rb > 0 else 1
			elif absi(rb) < 40:
				# Head on: away from the side she lies on; dead ahead, the side away from the nearest hull.
				pref = -1 if rb > 0 else (1 if rb < 0 else _free_hand(s, s_x[s], s_y[s], heading(s)))
			elif absi(FM.angle_diff(heading(s), heading(o))) >= 200:
				pref = 1 if rb > 0 else -1  # (crossing: toward her side, passing astern of her)
			else:
				pref = -1 if rb > 0 else 1
	if not hard:
		s_av[s] = 0
		return want
	if s_av[s] != 0:
		pref = s_av[s]
	var best := want
	var best_m := -1
	for k in range(1, AV_STEPS + 1):
		for sg: int in [pref, -pref]:
			var c := (want + sg * k * AV_STEP) & FM.ANGLE_MASK
			var m := _cpa_margin(s, c, v, near)
			if m >= 100 and _probe_clear(s, c, reach, edge_ok):
				s_av[s] = sg
				return c
			if m > best_m and _probe_clear(s, c, reach, edge_ok):
				best_m = m
				best = c
	# No heading clear: the clearest one, slowly.
	s_avs[s] = AV_SLOW
	s_av[s] = pref
	return best


## The least clearance % (100: clear) ship s keeps from the ships in `near`
## on heading h at speed v (U a tick).
func _cpa_margin(s: int, h: int, v: int, near: Array[int]) -> int:
	var worst := 100
	for o in near:
		if _cpa(s, h, v, o) < 0:
			continue
		var c := _clr(s, o) * 100
		var d2 := _cpa_d2
		if d2 >= c * c:
			continue
		worst = mini(worst, FM.isqrt(d2) * 100 / c)
	return worst


## The range (m) ship s engages at: the loaded shot's (the next one's while
## reloading), at most four fifths of her gun range.
func _want_range(s: int) -> int:
	if ST.is_galley(s_type[s]):
		return MSL_STAND
	var rng := shot_range(s, ST.SHOT_ROUND)
	return mini(int(RANGE_PREF[s_ld[s * 2]]) if s_rl[s * 2] == 0 else int(RANGE_PREF[s_shot[s]]), rng * 8 / 10)


## Where ship s closes on target t from far off (the engagement rule,
## 2026-11-12): [x, y], her range off t on its windward side when she gets
## there in no more than WINDWARD_PCT % of the time to its lee side (by
## the distance over her drive on each bearing), else on its lee side.
## Rowed ships: straight at t.
func _closing(s: int, t: int) -> Array:
	if ST.stat(s_type[s], "oars") != 0:
		return [s_x[t], s_y[t]]
	var want_r := _want_range(s)
	var ox := _r12(FM.cos_a(w_from) * want_r) * U
	var oy := _r12(FM.sin_a(w_from) * want_r) * U
	var wx := s_x[t] + ox
	var wy := s_y[t] + oy
	var lx := s_x[t] - ox
	var ly := s_y[t] - oy
	var tw := FM.approx_len(wx - s_x[s], wy - s_y[s]) / U * 100 / maxi(drive(s, FM.atan2_a(wy - s_y[s], wx - s_x[s])), 1)
	var tl := FM.approx_len(lx - s_x[s], ly - s_y[s]) / U * 100 / maxi(drive(s, FM.atan2_a(ly - s_y[s], lx - s_x[s])), 1)
	if tw * 100 <= tl * WINDWARD_PCT:
		return [wx, wy]
	return [lx, ly]


## Engage target t: close on it from far off by the engagement rule
## (_closing), then keep a broadside on at the loaded shot's range,
## presenting the loaded side; open the range when too close.
func _engage_heading(s: int, t: int) -> int:
	if ST.stat(s_type[s], "ram") > 0 and ST.is_galley(s_type[s]):
		return _ram_heading(s, t)
	var dx := s_x[t] - s_x[s]
	var dy := s_y[t] - s_y[s]
	var d := FM.approx_len(dx, dy) / U
	var bt := FM.atan2_a(dy, dx)
	var want_r := _want_range(s)
	if lt_on[s] != 0 and ai_sides[u_side[s]] != 0 and d > want_r + 60 and _bw(t) > 2 * _bw(s):
		# (2026-11-13) The AI's light ship at a line ship: for her stern, to rake her.
		var th := heading(t)
		var rx := clampi(s_x[t] - _r12(FM.cos_a(th) * want_r) * U * 2 / 3, EDGE_M * U, (field_w - EDGE_M) * U)
		var ry := clampi(s_y[t] - _r12(FM.sin_a(th) * want_r) * U * 2 / 3, EDGE_M * U, (field_h - EDGE_M) * U)
		return _course(s, rx, ry)
	if d > want_r + 220:
		var cl := _closing(s, t)
		return _course(s, int(cl[0]), int(cl[1]))
	var cands: Array[int] = []
	if d > want_r + 60:
		cands = [(bt + 160) & FM.ANGLE_MASK, (bt - 160) & FM.ANGLE_MASK]
	elif d >= want_r - (15 if ST.is_galley(s_type[s]) else 50):  # (a galley opens inside her missile range)
		cands = [(bt + 256) & FM.ANGLE_MASK, (bt - 256) & FM.ANGLE_MASK]
	else:
		cands = [(bt + 340) & FM.ANGLE_MASK, (bt - 340) & FM.ANGLE_MASK]
	var h := heading(s)
	var best := h
	var bs := 1 << 30
	for i in 2:
		var c := cands[i]
		# cands[0] (bt + x) puts the target to port, cands[1] to starboard.
		var score := absi(FM.angle_diff(h, c))
		if s_rl[s * 2 + i] > 0:
			score += 160
		if score < bs or (score == bs and FM.angle_diff(h, c) * _free_hand(s, s_x[s], s_y[s], h) > 0):
			bs = score  # (2026-11-26, the side edge: alike, the way away from the nearest hull; was cands[0])
			best = c
	return best


func _board_heading(s: int, t: int) -> int:
	var dx := s_x[t] - s_x[s]
	var dy := s_y[t] - s_y[s]
	var d := FM.approx_len(dx, dy) / U
	var galley := ST.is_galley(s_type[s])
	if galley and ST.stat(s_type[s], "corvus") != 0:
		# (R1) The corvus: a ram ship comes in as for a ram (the bridge drops
		# once the blow has stopped her alongside); else straight at her
		# (where she will be), dashing the last RUN_M m.
		if ST.stat(s_type[s], "ram") > 0:
			return _ram_heading(s, t)
		var cl := _lead_point(s, t, d)
		_run_stroke(s, d - ST.stat(s_type[s], "len") / 2 <= RUN_M)
		return FM.atan2_a(int(cl[1]) - s_y[s], int(cl[0]) - s_x[s])
	var th := heading(t)
	var lead := clampi(d * 10 / maxi(s_spd[s] * 10 / U, 2), 0, 60)  # ticks ahead
	var tx := s_x[t] + _r12(FM.cos_a(th) * s_spd[t]) * lead / 4
	var ty := s_y[t] + _r12(FM.sin_a(th) * s_spd[t]) * lead / 4
	if _pack_wait(s, t, d):
		# (2026-11-16, the boarding pack) Hove to outside her reach till the pack is up: they go in together.
		s_sail[s] = 0
		return FM.atan2_a(ty - s_y[s], tx - s_x[s])
	if d > 90 and ST.dead_zone_m(s_type[t], s_type[s]) > 0:
		# (2026-11-16, the dead zone) A low craft at a tall ship: straight in through her fire at full sail or
		# stroke, to get under her guns (the stern run is longer and she turns her broadside on it anyway).
		s_sail[s] = 2
		return _course(s, tx, ty)
	if d > 90:
		# Come up under her stern, where her broadsides do not bear.
		var back := ST.stat(s_type[t], "len") / 2 + mini(d / 3, 70)
		var ax := tx - _r12(FM.cos_a(th) * back) * U
		var ay := ty - _r12(FM.sin_a(th) * back) * U
		s_sail[s] = 1 if galley else 2  # (a galley cruises in)
		return _course(s, ax, ay)
	# Close: come up alongside, matching her speed.
	var mine := s_spd[s]
	if mine > s_spd[t] + 200 and d < 45:
		s_sail[s] = 0
	elif mine > s_spd[t] + 120:
		s_sail[s] = 1
	else:
		s_sail[s] = 2
	if d > 30:
		return FM.atan2_a(ty - s_y[s], tx - s_x[s])
	return th


## A fire ship at her mark: at the mark's place a little ahead; lit inside
## FS_LIGHT_M, abandoned (the helm lashed on that heading) inside
## FS_ABANDON_M or FS_ABANDON_TICKS after.
func _fire_heading(s: int) -> int:
	var t := s_tgt[s]
	if t < 0 or u_state[t] != S_SAIL or s_lit[t] >= 0:
		if s_lit[s] < 0:
			s_mode[s] = M_FREE
			s_tgt[s] = -1
		return heading(s)
	var d := FM.approx_len(s_x[t] - s_x[s], s_y[t] - s_y[s]) / U
	var lead := clampi(d * 10 / maxi(s_spd[s] * 10 / U, 2), 0, 80)
	var th := heading(t)
	var tx := s_x[t] + _r12(FM.cos_a(th) * s_spd[t]) * lead
	var ty := s_y[t] + _r12(FM.sin_a(th) * s_spd[t]) * lead
	var b := FM.atan2_a(ty - s_y[s], tx - s_x[s])
	s_sail[s] = 2
	var rowed := ST.stat(s_type[s], "oars") != 0
	if s_lit[s] < 0 and d < (FS_LIGHT_OARS_M if rowed else FS_LIGHT_M) and _can_light():
		_light(s)
	var ab_m := FS_ABANDON_OARS_M if rowed else FS_ABANDON_M
	if s_lit[s] >= 0 and s_aband[s] == 0 and (d < ab_m or tick - s_lit[s] >= FS_ABANDON_TICKS):
		_abandon(s, b)
		return heading(s) if s_mode[s] != M_HEAD else s_tx[s]
	return _course(s, tx, ty)


## Fire ship s is set alight (by her crew, or by a shot into her
## combustibles): she burns until she sinks; away from her mark her crew
## leave her at once.
func _light(s: int) -> void:
	if s_lit[s] >= 0:
		return
	s_lit[s] = tick
	s_burn[s] = FIRE_MAX
	s_sail[s] = 2
	stats["fireships"] = int(stats["fireships"]) + 1
	_event(EV_LIT, s, 0, s_tgt[s], 0, 0)
	if s_mode[s] != M_FIRE:
		_abandon(s, heading(s))


## (2026-11-26, the weather) A fire ship's crew can light her: not in rain (tier 2+) or a blizzard (Wx.fire_ok, the
## land's rule for fire shot). A fire set by a shot into her combustibles or by a burning ship still lights her.
func _can_light() -> bool:
	return wx_on == 0 or Wx.fire_ok(wx_t)


## Her crew lash the helm on heading h and take to the boat.
func _abandon(s: int, h: int) -> void:
	if s_aband[s] != 0:
		return
	s_aband[s] = 1
	s_crew[s] = 0
	s_mode[s] = M_HEAD
	s_tx[s] = h & FM.ANGLE_MASK
	_event(EV_ABANDON, s, 0, s_tgt[s], 0, 0)


## Set ship o alight at intensity lv at least (a new fire: the event).
func _ignite(o: int, lv: int) -> void:
	if u_state[o] == S_SUNK or u_state[o] == S_FLED:
		return
	if s_burn[o] == 0:
		stats["fires"] = int(stats["fires"]) + 1
		_event(EV_FIRE, o, 0, -1, 0, 0)
	s_burn[o] = clampi(maxi(s_burn[o], lv), 1, FIRE_MAX)
	if ST.is_fire(s_type[o]) and s_lit[o] < 0:
		_light(o)


func _flee_goal(s: int) -> void:
	if ST.is_galley(s_type[s]) and _galley_flee(s):
		return
	# The edge point (of the four nearest) farthest from the enemy.
	var cands := [[s_x[s], -60 * U], [s_x[s], (field_h + 60) * U], [-60 * U, s_y[s]], [(field_w + 60) * U, s_y[s]]]
	var best := 0
	var bv := -(1 << 60)
	for i in 4:
		var c: Array = cands[i]
		var dmin := 1 << 40
		for e in ordr:
			if u_side[e] != u_side[s] and u_state[e] == S_SAIL:
				dmin = mini(dmin, FM.approx_len(int(c[0]) - s_x[e], int(c[1]) - s_y[e]))
		var own := FM.approx_len(int(c[0]) - s_x[s], int(c[1]) - s_y[s])
		var v := dmin - own * 2
		var b := FM.atan2_a(int(c[1]) - s_y[s], int(c[0]) - s_x[s])
		v -= (100 - drive(s, b)) * 8 * U
		if v > bv:
			bv = v
			best = i
	s_flee_x[s] = int(cands[best][0])
	s_flee_y[s] = int(cands[best][1])


# --------------------------------------------------------------- movement ---

## Metres of her turning circle's radius at her speed and turn rate (the
## goal she passed inside it counts as reached: no circling round it).
func _turn_r(s: int) -> int:
	return s_spd[s] * 2546 / (1000 * _turn_rate16(s))


func _turn_rate16(s: int) -> int:
	var ty := s_type[s]
	var r := ST.stat(ty, "turn") * 16384 / 36000
	var half := maxi(_vmax(s) / 2, 1)
	var pct := 25 + 75 * mini(s_spd[s], half) / half
	if ST.stat(ty, "oars") != 0:
		pct = maxi(pct, 60)
	return maxi(r * pct / 100, 1)


func _move(s: int) -> void:
	var st := u_state[s]
	if st == S_SUNK or st == S_FLED:
		return
	var ty := s_type[s]
	if s_grap[s] >= 0:
		_hold_alongside(s)
		return
	if s_fsg[s] >= 0:
		_fs_alongside(s)
		return
	# Turning: the short way at her turn rate; a heading nearly astern
	# (TURN_ASTERN or more off) always to starboard, so a goal wavering
	# either side of dead astern never has her swing back and forth.
	var h := heading(s)
	var want := s_want[s]
	if st == S_SAIL and want >= 0 and want != h:
		var diff := FM.angle_diff(h, want)
		var rate := _turn_rate16(s)
		if absi(diff) * 16 <= rate:
			s_h16[s] = want * 16
		else:
			var stb := diff > 0
			if absi(diff) >= TURN_ASTERN:
				# (2026-11-26, the side edge) Nearly astern: round by the side away from the nearest hull (else toward
				# the middle), judged on the line of her goal, so her own turn does not change it and a goal wavering
				# about dead astern does not swing her; was always starboard.
				stb = true if dbg_side & 2 != 0 else _free_hand(s, s_x[s], s_y[s], want) < 0
			s_h16[s] = (s_h16[s] + (rate if stb else -rate)) & 16383
	h = heading(s)
	# Speed.
	var tv := target_speed(s)
	var v := s_spd[s]
	if tv > v:
		v += maxi((tv - v) / 40, 1)
	elif tv < v:
		v -= maxi((v - tv) / 25, 1)
	s_spd[s] = maxi(v, 0)
	# Way and leeway.
	var lee := 31 * w_str / 100
	if st != S_SAIL:
		lee = lee * 3 / 2
	var wt := (w_from + FM.ANGLE_HALF) & FM.ANGLE_MASK
	var nx := s_x[s] + _r12(FM.cos_a(h) * s_spd[s]) + _r12(FM.cos_a(wt) * lee)
	var ny := s_y[s] + _r12(FM.sin_a(h) * s_spd[s]) + _r12(FM.sin_a(wt) * lee)
	# The edge: a fleeing ship (or any not fighting) leaves the battle.
	var out := nx < 0 or ny < 0 or nx > field_w * U or ny > field_h * U
	if out:
		if st == S_SAIL and s_mode[s] == M_FLEE:
			u_state[s] = S_FLED
			s_end_t[s] = tick
			stats["fled"] = int(stats["fled"]) + 1
			_event(EV_FLED, s, 0, -1, 0, 0)
			return
		# Held at the edge: she slides along it (and the navigator turns her in).
		nx = clampi(nx, 0, field_w * U)
		ny = clampi(ny, 0, field_h * U)
		s_spd[s] = s_spd[s] * 15 / 16
	# Land: the bow and the hull's middle.
	var half := ST.stat(ty, "len") * U / 2
	var bx := nx + _r12(FM.cos_a(h) * half)
	var by := ny + _r12(FM.sin_a(h) * half)
	if _blocked(s, s_x[s], s_y[s]) and st == S_SAIL:
		# Aground amidships: she works off, slowly and without leeway, once
		# her bow points at open water within 60 m (the steering turns her).
		s_spd[s] = mini(s_spd[s], _vmax(s) / 10)
		var ok := false
		for m: int in [20, 40, 60]:
			if not _blocked(s, s_x[s] + _r12(FM.cos_a(h) * m) * U, s_y[s] + _r12(FM.sin_a(h) * m) * U):
				ok = true
				break
		if ok:
			s_x[s] = clampi(s_x[s] + _r12(FM.cos_a(h) * s_spd[s]), 0, field_w * U)
			s_y[s] = clampi(s_y[s] + _r12(FM.sin_a(h) * s_spd[s]), 0, field_h * U)
		else:
			s_spd[s] = 0
		return
	if _blocked(s, bx, by) or _blocked(s, nx, ny):
		if s_spd[s] > _vmax(s) / 5 and s_ground[s] <= tick:
			s_hull[s] = maxi(s_hull[s] - maxi(s_hull0[s] / 40, 1), 0)
			stats["grounded"] = int(stats["grounded"]) + 1
			_event(EV_GROUND, s, 0, -1, 0, 0)
			s_ground[s] = tick + 50
		s_spd[s] = 0
		if not _blocked(s, nx, ny) and _blocked(s, bx, by):
			# The bow is on the bank: she lies there (the steering turns her off).
			return
		# The middle too: back her off along her wake.
		var px := s_x[s] - _r12(FM.cos_a(h) * 2 * U)
		var py := s_y[s] - _r12(FM.sin_a(h) * 2 * U)
		if not _blocked(s, px, py):
			s_x[s] = px
			s_y[s] = py
		return
	s_x[s] = nx
	s_y[s] = ny


## A grappled pair: the defender drifts, the boarder lies alongside her.
func _hold_alongside(s: int) -> void:
	var o := s_grap[s]
	s_spd[s] = s_spd[s] * 7 / 8
	if s_boarder[s] == 0:
		var lee := 20 * w_str / 100
		var wt := (w_from + FM.ANGLE_HALF) & FM.ANGLE_MASK
		var nx := s_x[s] + _r12(FM.cos_a(wt) * lee) + _r12(FM.cos_a(heading(s)) * s_spd[s])
		var ny := s_y[s] + _r12(FM.sin_a(wt) * lee) + _r12(FM.sin_a(heading(s)) * s_spd[s])
		if not _blocked(s, nx, ny):
			s_x[s] = clampi(nx, 0, field_w * U)
			s_y[s] = clampi(ny, 0, field_h * U)
		return
	# The boarder: beside her, on the side it came from, heading with her.
	var oh := heading(o)
	var side := _beam_of(o, s_x[s], s_y[s])
	var along := 0
	var m := s_join[s]
	if m >= 0:
		# A joiner: the first boarder's other side, then hers again fore and aft (by rank among the joiners).
		var ms := _beam_of(o, s_x[m], s_y[m])
		var r := 0
		for j in s:
			if s_join[j] == m:
				r += 1
		side = -ms if r % 2 == 0 else ms
		if r > 0:
			along = ((r + 1) / 2) * ST.stat(s_type[o], "len") / 3 * (1 if r % 4 < 2 else -1)
	var gap := (ST.stat(s_type[s], "beam") + ST.stat(s_type[o], "beam")) / 2 + 2
	var pa := (oh + side * 256) & FM.ANGLE_MASK
	var gx := s_x[o] + _r12(FM.cos_a(pa) * gap) * U + _r12(FM.cos_a(oh) * along) * U
	var gy := s_y[o] + _r12(FM.sin_a(pa) * gap) * U + _r12(FM.sin_a(oh) * along) * U
	s_x[s] += (gx - s_x[s]) / 6
	s_y[s] += (gy - s_y[s]) / 6
	var dh := FM.angle_diff(heading(s), oh)
	s_h16[s] = (s_h16[s] + clampi(dh * 16, -40, 40)) & 16383


## A fire ship grappled to ship o: she lies along o's side and goes with her.
func _fs_alongside(s: int) -> void:
	var o := s_fsg[s]
	var oh := heading(o)
	var side := _beam_of(o, s_x[s], s_y[s])
	var gap := (ST.stat(s_type[s], "beam") + ST.stat(s_type[o], "beam")) / 2 + 2
	var pa := (oh + side * 256) & FM.ANGLE_MASK
	var gx := s_x[o] + _r12(FM.cos_a(pa) * gap) * U
	var gy := s_y[o] + _r12(FM.sin_a(pa) * gap) * U
	s_x[s] += (gx - s_x[s]) / 4
	s_y[s] += (gy - s_y[s]) / 4
	s_spd[s] = s_spd[o]
	var dh := FM.angle_diff(heading(s), oh)
	s_h16[s] = (s_h16[s] + clampi(dh * 16, -48, 48)) & 16383


## Ships too close push apart; boarders grapple their target; a lit fire
## ship grapples whatever she touches and sets it alight.
func _contacts() -> void:
	if gal_on != 0:
		_rams()
	var tw := PackedInt32Array()
	tw.resize(n_units)
	tw.fill(-1)
	# (2026-11-26) Every pair's push is worked out from the places at the start of the contacts and applied
	# together after (a ship pushed by two hulls takes both); one by one, the ship listed first moved before the
	# next pair was measured. Each ship's touching partner is the nearest one.
	var one := dbg_off & 8 != 0
	var mx := PackedInt32Array()
	var my := PackedInt32Array()
	var twd := PackedInt32Array()
	mx.resize(n_units)
	my.resize(n_units)
	twd.resize(n_units)
	mx.fill(0)
	my.fill(0)
	twd.fill(1 << 40)
	for ia in n_units:
		var a := ordr[ia]
		if u_state[a] == S_SUNK or u_state[a] == S_FLED:
			continue
		for ib in range(ia + 1, n_units):
			var b := ordr[ib]
			if u_state[b] == S_SUNK or u_state[b] == S_FLED:
				continue
			if s_grap[a] == b or s_grap[b] == a or s_fsg[a] == b or s_fsg[b] == a:
				continue
			var dx := s_x[b] - s_x[a]
			var dy := s_y[b] - s_y[a]
			var lim := (ST.stat(s_type[a], "len") + ST.stat(s_type[b], "len")) * U * 30 / 100
			if absi(dx) > lim * 2 or absi(dy) > lim * 2:
				continue
			var d := FM.approx_len(dx, dy)
			if d < lim:
				var push := (lim - d) / 2 + 1
				var ang := FM.atan2_a(dy, dx) if d > 0 else ((s_rank[a] * 2 + u_side[a]) * 97) & FM.ANGLE_MASK
				var px := _r12(FM.cos_a(ang) * push)
				var py := _r12(FM.sin_a(ang) * push)
				if one:
					if not _blocked(a, s_x[a] - px, s_y[a] - py) and s_grap[a] < 0:
						s_x[a] -= px
						s_y[a] -= py
					if not _blocked(b, s_x[b] + px, s_y[b] + py) and s_grap[b] < 0:
						s_x[b] += px
						s_y[b] += py
				else:
					mx[a] -= px
					my[a] -= py
					mx[b] += px
					my[b] += py
				# (2026-11-12) Friends slide past with a little way lost; enemies foul each other more. A ship
				# bearing away after touching (UNSTICK_TICKS) loses none.
				var keep := 49 if u_side[a] == u_side[b] else 47
				if s_touch[a] < UNSTICK_TICKS:
					s_spd[a] = s_spd[a] * keep / 50
				if s_touch[b] < UNSTICK_TICKS:
					s_spd[b] = s_spd[b] * keep / 50
				if one:
					if tw[a] < 0:
						tw[a] = b
					if tw[b] < 0:
						tw[b] = a
				else:
					if d < twd[a]:
						twd[a] = d
						tw[a] = b
					if d < twd[b]:
						twd[b] = d
						tw[b] = a
	if not one:
		for s in ordr:
			if (mx[s] != 0 or my[s] != 0) and s_grap[s] < 0 and not _blocked(s, s_x[s] + mx[s], s_y[s] + my[s]):
				s_x[s] += mx[s]
				s_y[s] += my[s]
	for s in ordr:
		if tw[s] >= 0:
			s_touch[s] += 1
			s_tw[s] = tw[s]
		else:
			s_touch[s] = 0
			s_tw[s] = -1
	for s in ordr:
		if u_state[s] != S_SAIL or s_mode[s] != M_BOARD or s_grap[s] >= 0:
			continue
		var t := s_tgt[s]
		if t < 0 or not (u_state[t] == S_SAIL or u_state[t] == S_STRUCK) or s_lit[t] >= 0:
			continue
		var jm := -1
		if s_grap[t] >= 0:
			jm = _join_of(s, t)  # (joint boarding: a dugout joins a friend's melee on her)
			if jm < 0:
				continue
		var d2 := FM.approx_len(s_x[t] - s_x[s], s_y[t] - s_y[s])
		var reach := ((ST.stat(s_type[s], "len") + ST.stat(s_type[t], "len")) * 40 / 100 + 8) * U
		if d2 > reach:
			continue
		var vx := _r12(FM.cos_a(heading(s)) * s_spd[s]) - _r12(FM.cos_a(heading(t)) * s_spd[t])
		var vy := _r12(FM.sin_a(heading(s)) * s_spd[s]) - _r12(FM.sin_a(heading(t)) * s_spd[t])
		if FM.approx_len(vx, vy) > 360 and s_spd[t] > 150:
			continue
		if jm >= 0:
			_join(s, t, jm)
		else:
			_grapple(s, t, 1 if ST.stat(s_type[s], "corvus") != 0 else 0)
	if gal_on != 0:
		_corvus()
	for s in ordr:
		if s_lit[s] < 0 or s_fsg[s] >= 0 or u_state[s] != S_SAIL:
			continue
		for o in ordr:
			if o == s or u_state[o] == S_SUNK or u_state[o] == S_FLED or s_lit[o] >= 0:
				continue
			var lim2 := ((ST.stat(s_type[s], "len") + ST.stat(s_type[o], "len")) * 45 / 100 + 4) * U
			var ddx := s_x[o] - s_x[s]
			var ddy := s_y[o] - s_y[s]
			if absi(ddx) > lim2 or absi(ddy) > lim2 or FM.approx_len(ddx, ddy) > lim2:
				continue
			s_fsg[s] = o
			s_fs_t[s] = tick
			stats["fire_contacts"] = int(stats["fire_contacts"]) + 1
			_event(EV_FS_CONTACT, s, 0, o, 0, 0)
			_ignite(o, FS_FIRE)
			break


func _grapple(s: int, t: int, cv: int = 0) -> void:
	s_grap[s] = t
	s_grap[t] = s
	s_boarder[s] = 1
	s_boarder[t] = 0
	s_bd_t[s] = tick
	s_mode[s] = M_FREE
	stats["boardings"] = int(stats["boardings"]) + 1
	if cv != 0:
		# (2026-11-26) Every grapple a corvus ship makes is a corvus boarding (the design's rule, EV_GRAPPLE b 1), the
		# ordinary boarding rule's too (her mark slowed by a blow); was counted only when _corvus() dropped it.
		stats["corvus"] = int(stats.get("corvus", 0)) + 1
	_event(EV_GRAPPLE, s, cv, t, 0, 0)
	if u_state[t] == S_STRUCK:
		_capture(t, s)
		return
	if deck_on != 0:
		s_bd_wait[s] = 1
	else:
		_deck_open(s, t)
		k_cv[s] = cv


## Joint boarding (2026-11-01; every ship since 2026-11-16, pooled boarding):
## the first boarder whose deck melee on ship t ship s may join (t grappled
## by a boarder of s's side, its melee on; not with the outside melee,
## "deck" 1), else -1. (A fire row never boards: _order and _think.) A war
## galley keeps her own rules (the corvus, R1): she never joins.
func _join_of(s: int, t: int) -> int:
	if deck_on != 0 or u_state[t] != S_SAIL or ST.is_galley(s_type[s]):
		return -1
	var m := s_grap[t]
	if m < 0 or s_boarder[t] != 0 or s_grap[m] != t or s_boarder[m] == 0 or s_join[m] >= 0:
		return -1
	if u_side[m] != u_side[s] or k_on[m] == 0:
		return -1
	return m


## Dugout s grapples t alongside first boarder m and her boarding party joins
## side 0 of m's melee: new figures at free cells of m's deck while slots
## remain (her own kit and quality), else spread over side 0's figures.
func _join(s: int, t: int, m: int) -> void:
	s_grap[s] = t
	s_boarder[s] = 1
	s_join[s] = m
	s_bd_t[s] = tick
	s_mode[s] = M_FREE
	stats["boardings"] = int(stats["boardings"]) + 1
	stats["joins"] = int(stats["joins"]) + 1
	_event(EV_GRAPPLE, s, 0, t, 1, 0)
	var base := m * FIG
	if s_jw[m] == 0:
		# The first join: from now on side 0's losses are pooled and split at the end.
		var have := 0
		for i in DECK_FIG:
			have += f_n[base + i]
		s_jw[m] = maxi(have, 1)
		k_jl[m] = 0
		k_dw[m] = 0
	var crew := s_crew[s] * _deck_pct(s) / 100
	var troops := s_troops[s]
	var men := crew + troops
	s_jw[s] = maxi(men, 1)
	if men <= 0:
		return
	var now := 0
	for i in DECK_FIG:
		now += f_n[base + i]
	k2_mor[m * 2] = (k2_mor[m * 2] * now + clampi(s_mor[s] + DECK_RUSH, 20, 170) * men) / maxi(now + men, 1)
	k2_men0[m * 2] += men
	# Free cells of the boarder's deck (from the rail back, amidships out) and free figure slots.
	var occ := {}
	for i in FIG:
		if f_n[base + i] > 0:
			occ[f_y[base + i] * 256 + f_x[base + i]] = 1
	var cells: Array[int] = []
	var x0 := k_ax0[m]
	var ln := k_la[m]
	for y in range(k_hb[m] - 1, -1, -1):
		for k in ln:
			var off := (k + 1) / 2 * (1 if k % 2 == 1 else -1)
			var x := x0 + ln / 2 + off
			if x >= x0 and x < x0 + ln and _deck_walk(m, x, y) and not occ.has(y * 256 + x):
				cells.append(y * 256 + x)
	var slots: Array[int] = []
	for i in DECK_FIG:
		if f_n[base + i] <= 0:
			slots.append(i)
	var nf := mini(slots.size(), cells.size())
	if nf <= 0:
		# No room: her men stand in with side 0's figures (index order, the remainder to the first).
		var live: Array[int] = []
		for i in DECK_FIG:
			if f_n[base + i] > 0:
				live.append(i)
		if live.is_empty():
			return
		for li in live.size():
			f_n[base + live[li]] += men / live.size() + (men % live.size() if li == 0 else 0)
		return
	var nt := 0
	if troops > 0:
		nt = clampi((nf * troops + men / 2) / maxi(men, 1), 1, nf if crew <= 0 else maxi(nf - 1, 1))
		nt = mini(nt, troops)
	var nc := mini(nf - nt, crew) if crew > 0 else 0
	var b := -1
	for k in TK_MAX:
		if b < 0 and s_tkp[(s * TK_MAX + k) * TKP] > 0:
			b = (s * TK_MAX + k) * TKP
	for i in nt:
		var c := cells[i]
		var n := troops / nt + (1 if i < troops % nt else 0)
		if b >= 0:
			_fig(base + slots[i], c % 256, c / 256, 0, 1, n, s_tkp[b + 1], s_tkp[b + 2], s_tkp[b + 3], s_tkp[b + 4],
				s_tkp[b + 5], s_tkp[b + 6])
		else:
			_fig(base + slots[i], c % 256, c / 256, 0, 1, n, int(ST.DECK_TROOPS["atk"]), int(ST.DECK_TROOPS["def"]),
				int(ST.DECK_TROOPS["shot"]), int(ST.DECK_TROOPS["rng"]), int(ST.DECK_TROOPS["shots"]),
				int(ST.DECK_TROOPS["rl"]))
	for i in nc:
		var c2 := cells[nt + i]
		var n2 := crew / nc + (1 if i < crew % nc else 0)
		_fig(base + slots[nt + i], c2 % 256, c2 / 256, 0, 0, n2, s_ck_atk[s] * s_bq[s] / 100,
			s_ck_def[s] * s_bq[s] / 100, s_ck_shot[s], s_ck_rng[s], s_ck_sh[s], s_ck_rl[s])


## % of boarder s's crew in her boarding party.
func _deck_pct(s: int) -> int:
	return CANOE_DECK_PCT if ST.stat(s_type[s], "canoe") != 0 else DECK_BOARD_PCT


## Melee m is over: its pooled side-0 losses are charged to the first boarder
## and her joiners by the men each put in (a dropped joiner's share to
## nobody, the remainder to the first boarder; troops first), and the
## joiners cast off.
func _join_settle(m: int) -> void:
	if s_jw[m] == 0:
		return
	var tot := s_jw[m] + k_dw[m]
	for j in ordr:
		if s_join[j] == m:
			tot += s_jw[j]
	var l := k_jl[m]
	var given := l * k_dw[m] / maxi(tot, 1)
	for j in ordr:
		if s_join[j] != m:
			continue
		var sh := l * s_jw[j] / maxi(tot, 1)
		given += sh
		_charge_men(j, sh)
		s_grap[j] = -1
		s_boarder[j] = 0
		s_bd_wait[j] = 0
		s_join[j] = -1
		s_jw[j] = 0
		s_mode[j] = M_FREE
	_charge_men(m, l - given)
	s_jw[m] = 0
	k_jl[m] = 0
	k_dw[m] = 0


## n men of ship s lost in a deck melee: troops first, then crew.
func _charge_men(s: int, n: int) -> void:
	if n <= 0:
		return
	var tl := mini(n, s_troops[s])
	s_troops[s] -= tl
	s_crew[s] = maxi(s_crew[s] - (n - tl), 0)


# ------------------------------------------------------------- deck melee ---

## Every DECK_EVERY ticks: each boarding under way fights a deck step.
func _decks() -> void:
	for s in ordr:
		if k_on[s] != 0:
			if s_grap[s] < 0 or s_boarder[s] == 0:
				_deck_close(s)
			else:
				_deck_step(s)


## The deck melee between boarder s and target t begins: the two decks side
## by side (the boarder's rows on top, the rail between), each side's men as
## figures (the boarding party / every defender), the captain at the stern.
func _deck_open(s: int, t: int) -> void:
	var la := clampi(ST.stat(s_type[s], "len") / DECK_CELL_M, 5, 28)
	var lb := clampi(ST.stat(s_type[t], "len") / DECK_CELL_M, 5, 28)
	var w := maxi(la, lb)
	k_on[s] = 1
	k_t0[s] = tick
	k_w[s] = w
	k_hb[s] = clampi(ST.stat(s_type[s], "beam") / DECK_CELL_M, 2, 7)
	k_ht[s] = clampi(ST.stat(s_type[t], "beam") / DECK_CELL_M, 2, 7)
	k_ax0[s] = (w - la) / 2
	k_la[s] = la
	k_bx0[s] = (w - lb) / 2
	k_lb[s] = lb
	k_step[s] = 0
	var base := s * FIG
	for i in FIG:
		f_n[base + i] = 0
	_deck_side(s, 0, s, s_crew[s] * _deck_pct(s) / 100, s_troops[s])
	_deck_side(s, 1, t, s_crew[t], s_troops[t])
	k2_mor[s * 2] = clampi(s_mor[s] + DECK_RUSH, 20, 170)
	k2_mor[s * 2 + 1] = clampi(s_mor[t], 20, 170)
	stats["deck_fights"] = int(stats["deck_fights"]) + 1


## Deck cell (x, y) of melee slot m can be stood on (its ship's deck, not a mast).
func _deck_walk(m: int, x: int, y: int) -> bool:
	var hb := k_hb[m]
	if y < 0 or y >= hb + k_ht[m] or x < 0 or x >= k_w[m]:
		return false
	var mine := y < hb
	var x0 := k_ax0[m] if mine else k_bx0[m]
	var ln := k_la[m] if mine else k_lb[m]
	if x < x0 or x >= x0 + ln:
		return false
	var mid := hb / 2 if mine else hb + k_ht[m] / 2
	if y == mid:
		var ty := s_type[m] if mine else s_type[s_grap[m]]
		for f in _masts(ty):
			if x == x0 + ln / 2 + int(f) * ln / 100:
				return false
	return true


## Mast places of ship type ty: % of the length from amidships toward the bow.
## By the row's masts (ST.masts; it was the keys "sloop", "brigantine" and "fire_ship" until 2026-11-01).
static func _masts(ty: int) -> Array:
	match ST.masts(ty):
		0:
			return []
		1:
			return [12]
		2:
			return [22, -12]
	return [30, 2, -25]


## Side `side` (0 boarders, 1 defenders) of melee m: ship `ship`'s crew and
## troops as figures, the soldiers at the rail, the crew behind, the captain
## at the stern.
func _deck_side(m: int, side: int, ship: int, crew: int, troops: int) -> void:
	var hb := k_hb[m]
	var rows: Array[int] = []
	if side == 0:
		for y in range(hb - 1, -1, -1):
			rows.append(y)
	else:
		for y in range(hb, hb + k_ht[m]):
			rows.append(y)
	var x0 := k_ax0[m] if side == 0 else k_bx0[m]
	var ln := k_la[m] if side == 0 else k_lb[m]
	# Cells from the rail back, amidships out.
	var cells: Array[int] = []
	for y in rows:
		for k in ln:
			var off := (k + 1) / 2 * (1 if k % 2 == 1 else -1)
			var x := x0 + ln / 2 + off
			if x >= x0 and x < x0 + ln and _deck_walk(m, x, y):
				cells.append(y * 256 + x)
	var base := m * FIG + side * DECK_FIG
	var men := crew + troops
	var cap_n := mini(ST.DECK_CAPTAIN_MEN, crew)
	var nf := mini(DECK_FIG, cells.size())
	k2_men0[m * 2 + side] = men
	k2_cap[m * 2 + side] = 0
	if men <= 0 or nf <= 0:
		return
	# The captain and his mates at the stern (the last row's first cell
	# from the stern end).
	var slot := 0
	if cap_n > 0 and nf >= 2:
		var cy: int = rows[rows.size() - 1]
		var cx := x0 + 1
		if not _deck_walk(m, cx, cy):
			cx = x0 + 2
		cells.erase(cy * 256 + cx)
		_fig(base, cx, cy, side, 2, cap_n, s_ck_atk[ship] * s_bq[ship] / 100 * ST.DECK_CAPTAIN_ATK / 100 * s_cq[ship] / 100,
			s_ck_def[ship] * ST.DECK_CAPTAIN_DEF / 100 * s_cq[ship] / 100, _wx_pw(s_ck_shot[ship], s_ck_pw[ship]),
			s_ck_rng[ship], 2, 10)
		slot = 1
		crew -= cap_n
		nf -= 1
		k2_cap[m * 2 + side] = 1
	var nt := 0
	if troops > 0:
		nt = clampi((nf * troops + men / 2) / maxi(men, 1), 1, nf if crew <= 0 else maxi(nf - 1, 1))
	var nc := nf - nt if crew > 0 else 0
	var ci := 0
	# Soldiers by kit (their % of the troops), then the crew.
	var kits: Array = []
	var pct_sum := 0
	for k in TK_MAX:
		var pct := s_tkp[(ship * TK_MAX + k) * TKP]
		if pct > 0:
			kits.append(k)
			pct_sum += pct
	var left_t := troops
	var left_f := nt
	if kits.is_empty():
		kits = [-1]
		pct_sum = 100
	for ki in kits.size():
		var k: int = kits[ki]
		var b := (ship * TK_MAX + k) * TKP if k >= 0 else -1
		var pct := s_tkp[b] if b >= 0 else 100
		if left_f <= 0 or left_t <= 0:
			break
		var gm := left_t if ki == kits.size() - 1 else mini(troops * pct / maxi(pct_sum, 1), left_t)
		var gf := left_f if ki == kits.size() - 1 else clampi(nt * pct / maxi(pct_sum, 1), 1, left_f)
		left_t -= gm
		left_f -= gf
		gf = mini(gf, gm)
		for i in gf:
			if ci >= cells.size():
				break
			var c := cells[ci]
			ci += 1
			var n := gm / gf + (1 if i < gm % gf else 0)
			if b >= 0:
				_fig(base + slot, c % 256, c / 256, side, 1, n, s_tkp[b + 1], s_tkp[b + 2],
					_wx_pw(s_tkp[b + 3], s_tk_pw[ship * TK_MAX + k]), s_tkp[b + 4], s_tkp[b + 5], s_tkp[b + 6])
			else:
				_fig(base + slot, c % 256, c / 256, side, 1, n, int(ST.DECK_TROOPS["atk"]), int(ST.DECK_TROOPS["def"]),
					_wx_pw(int(ST.DECK_TROOPS["shot"]), 1), int(ST.DECK_TROOPS["rng"]), int(ST.DECK_TROOPS["shots"]),
					int(ST.DECK_TROOPS["rl"]))
			slot += 1
	nc = mini(nc + maxi(left_f, 0), crew)
	for i in nc:
		if ci >= cells.size():
			break
		var c2 := cells[ci]
		ci += 1
		var n2 := crew / nc + (1 if i < crew % nc else 0)
		_fig(base + slot, c2 % 256, c2 / 256, side, 0, n2, s_ck_atk[ship] * s_bq[ship] / 100, s_ck_def[ship] * s_bq[ship] / 100,
			_wx_pw(s_ck_shot[ship], s_ck_pw[ship]), s_ck_rng[ship], s_ck_sh[ship], s_ck_rl[ship])
		slot += 1


## The weather on deck: a volley's shot % `shot` of a powder weapon (pw 1) kills 100 / (100 + wx_rl) of the clear day's
## (the land's reload factor as an effect: a deck volley is one or two shots, so a longer reload would not show).
func _wx_pw(shot: int, pw: int) -> int:
	if wx_rl == 0 or pw == 0:
		return shot
	return shot * 100 / (100 + wx_rl)


func _fig(i: int, x: int, y: int, side: int, kind: int, n: int, atk: int, df: int, shot: int, rng: int, shots: int,
		rl: int) -> void:
	f_n[i] = maxi(n, 0)
	f_x[i] = x
	f_y[i] = y
	f_side[i] = side
	f_kind[i] = kind
	f_atk[i] = maxi(atk, 1)
	f_def[i] = maxi(df, 1)
	f_shot[i] = shot
	f_rng[i] = rng
	f_sh[i] = shots if rng > 0 and shot > 0 else 0
	f_rl[i] = maxi(rl, 10)
	f_ld[i] = 0


## One deck step of the melee of boarder s (see the header).
func _deck_step(s: int) -> void:
	var t := s_grap[s]
	var base := s * FIG
	var w := k_w[s]
	var h := k_hb[s] + k_ht[s]
	var occ := PackedInt32Array()
	occ.resize(w * h)
	occ.fill(-1)
	for i in FIG:
		if f_n[base + i] > 0:
			occ[f_y[base + i] * w + f_x[base + i]] = i
	var stepn := k_step[s]
	k_step[s] = stepn + 1
	var lost := [0, 0]
	var ships := [s, t]
	for kk in FIG:
		var i := kk if stepn % 2 == 0 else FIG - 1 - kk
		var fi := base + i
		if f_n[fi] <= 0:
			continue
		if f_ld[fi] > 0:
			f_ld[fi] = maxi(f_ld[fi] - DECK_EVERY, 0)
		var sd := f_side[fi]
		var best := -1
		var bd := 1 << 20
		for j in FIG:
			var fj := base + j
			if f_n[fj] <= 0 or f_side[fj] == sd:
				continue
			var d := maxi(absi(f_x[fj] - f_x[fi]), absi(f_y[fj] - f_y[fi]))
			if d < bd:
				bd = d
				best = j
		if best < 0:
			continue
		var fb := base + best
		var k := 0
		if bd <= 1:
			# Cold steel: shaken men strike weaker; a man on his own deck defends better.
			var atk := f_atk[fi] * (60 + clampi(k2_mor[s * 2 + sd], 0, 100) * 40 / 100) / 100
			var df := f_def[fb]
			if k_cv[s] != 0:
				if f_side[fb] == 0:
					df = df * DECK_BONUS_PCT / 100  # (over the corvus: the bonus is the boarders')
			elif (f_y[fb] < k_hb[s]) == (f_side[fb] == 0):
				df = df * DECK_BONUS_PCT / 100
			var p := DECK_KILL_PM * 2 * atk / maxi(atk + df, 1)
			if s_douse[ships[sd]] != 0:
				p = p * DOUSE_DECK_PCT / 100  # (her men half at the buckets)
			k = mini((f_n[fi] * p + _roll(1000)) / 1000, f_n[fb])
			stats["deck_steel_men"] = int(stats.get("deck_steel_men", 0)) + k
			stats["deck_steel_pm"] = int(stats.get("deck_steel_pm", 0)) + f_n[fi] * p
			stats["deck_steel_n"] = int(stats.get("deck_steel_n", 0)) + f_n[fi]
			f_hit[fi] = tick
		elif f_sh[fi] > 0 and f_ld[fi] == 0 and bd <= f_rng[fi]:
			# A volley: pistols over the rail, muskets, bows.
			var vp := f_shot[fi] * DECK_SHOT_PM
			if s_douse[ships[sd]] != 0:
				vp = vp * DOUSE_DECK_PCT / 100
			k = mini((f_n[fi] * vp + _roll(1000)) / 1000, f_n[fb])
			stats["deck_shot_men"] = int(stats.get("deck_shot_men", 0)) + k  # (read-only counters: tests/sea_wx_test.gd)
			stats["deck_shot_pm"] = int(stats.get("deck_shot_pm", 0)) + f_n[fi] * vp
			f_sh[fi] -= 1
			f_ld[fi] = f_rl[fi]
			f_hit[fi] = tick
			stats["deck_shots"] = int(stats["deck_shots"]) + 1
			_event(EV_DECK_SHOT, s, i, best, 0, 0)
		elif (stepn + i) % DECK_MOVE == 0:
			var dx := signi(f_x[fb] - f_x[fi])
			var dy := signi(f_y[fb] - f_y[fi])
			var tries: Array = [[dx, dy], [dx, 0], [0, dy]]
			if dx == 0:
				tries.append([1, dy])
				tries.append([-1, dy])
			elif dy == 0:
				tries.append([dx, 1])
				tries.append([dx, -1])
			for st2 in tries:
				var nx := f_x[fi] + int(st2[0])
				var ny := f_y[fi] + int(st2[1])
				if (int(st2[0]) == 0 and int(st2[1]) == 0) or not _deck_walk(s, nx, ny) or occ[ny * w + nx] >= 0:
					continue
				occ[f_y[fi] * w + f_x[fi]] = -1
				occ[ny * w + nx] = i
				f_x[fi] = nx
				f_y[fi] = ny
				break
		if k <= 0:
			continue
		f_n[fb] -= k
		var vs := 1 - sd
		var sh: int = ships[vs]
		if vs == 0 and s_jw[s] != 0:
			k_jl[s] += k  # (joined: pooled, split at the end, _join_settle)
		elif f_kind[fb] == 1:
			s_troops[sh] = maxi(s_troops[sh] - k, 0)
		else:
			s_crew[sh] = maxi(s_crew[sh] - k, 0)
		s_kills[ships[sd]] += k
		lost[vs] += k
		if f_n[fb] <= 0:
			f_n[fb] = 0
			occ[f_y[fb] * w + f_x[fb]] = -1
			if f_kind[fb] == 2:
				k2_cap[s * 2 + vs] = 0
				k2_mor[s * 2 + vs] -= DECK_CAPT_LOSS
				stats["captains_fallen"] = int(stats["captains_fallen"]) + 1
				_event(EV_CAPTAIN, s, vs, t, 0, 0)
	# Morale: the share of the men lost (less with the captain standing),
	# a little more when outnumbered.
	var men := [0, 0]
	for i in FIG:
		if f_n[base + i] > 0:
			men[f_side[base + i]] += f_n[base + i]
	for sd in 2:
		var l: int = lost[sd]
		if l > 0:
			var dm := l * DECK_MOR_LOSS / maxi(k2_men0[s * 2 + sd], 1)
			if k2_cap[s * 2 + sd] != 0:
				dm = dm * 3 / 4
			k2_mor[s * 2 + sd] -= maxi(dm, 1)
		if int(men[sd]) * 100 < int(men[1 - sd]) * 60:
			k2_mor[s * 2 + sd] -= 1
	var ma: int = men[0]
	var md: int = men[1]
	var age := tick - k_t0[s]
	var def_breaks := md == 0 or k2_mor[s * 2 + 1] <= 0 or md * 100 < ma * DECK_BREAK_DEF
	var att_breaks := ma == 0 or k2_mor[s * 2] <= 0 or (age >= 20 and ma * 100 < md * DECK_BREAK_ATT \
			and not (age < POOL_TICKS and _pool_coming(s, t)))
	stats["deck_ticks"] = int(stats["deck_ticks"]) + DECK_EVERY
	if def_breaks and not att_breaks:
		# The deck is lost: she strikes, and is taken.
		_event(EV_DECK_END, s, 0, t, 1, 0)
		stats["deck_taken"] = int(stats["deck_taken"]) + 1
		_capture(t, s)
	elif att_breaks and not def_breaks:
		_event(EV_DECK_END, s, 0, t, 2, 0)
		stats["deck_repelled"] = int(stats["deck_repelled"]) + 1
		_repelled(s, t, 0)
	elif (att_breaks and def_breaks) or age >= DECK_MAX_TICKS:
		# Both crews spent: the grapples are cut and the ships part.
		_event(EV_DECK_END, s, 0, t, 3, 0)
		stats["deck_spent"] = int(stats["deck_spent"]) + 1
		_repelled(s, t, 1)
		s_mor[t] -= 15


## (2026-11-16, pooled boarding) A friend of first boarder s is coming to
## board t too (her board order on t, not yet alongside, within POOL_M of
## t): s's men hold the rail for her (the DECK_BREAK_ATT test waits up to
## POOL_TICKS from the grapple) so the craft that board together are
## counted together.
func _pool_coming(s: int, t: int) -> bool:
	var sd := u_side[s]
	var lim := POOL_M * U
	for f in ordr:
		if f == s or u_side[f] != sd or u_state[f] != S_SAIL or s_grap[f] >= 0 or s_mode[f] != M_BOARD or s_tgt[f] != t:
			continue
		var dx := s_x[f] - s_x[t]
		var dy := s_y[f] - s_y[t]
		if absi(dx) <= lim and absi(dy) <= lim and FM.approx_len(dx, dy) <= lim:
			return true
	return false


## Boarder s's men are back aboard (thrown back, or spent: both = 1).
func _repelled(s: int, t: int, both: int) -> void:
	_ungrapple(s)
	if gal_on != 0:
		s_cv_t[s] = tick
	s_mor[s] -= 15 if both != 0 else 25
	s_mode[s] = M_FREE
	stats["repelled"] = int(stats["repelled"]) + 1
	_event(EV_REPELLED, s, both, t, 0, 0)


func _deck_close(m: int) -> void:
	_join_settle(m)
	k_on[m] = 0
	k_cv[m] = 0
	var base := m * FIG
	for i in FIG:
		f_n[base + i] = 0


## Men lost from ship s: troops and crew in proportion.
func _lose_men(s: int, n: int) -> void:
	var tot := s_crew[s] + s_troops[s]
	if tot <= 0 or n <= 0:
		return
	var tl := s_troops[s] * n / tot
	s_troops[s] = maxi(s_troops[s] - tl, 0)
	s_crew[s] = maxi(s_crew[s] - (n - tl), 0)


func _ungrapple(s: int) -> void:
	var t := s_grap[s]
	var jm := s_join[s]
	if jm >= 0:
		# A joiner leaving mid-melee (sunk, burnt): dropped; her men already across fight on, she is charged nothing.
		k_dw[jm] += s_jw[s]
		s_grap[s] = -1
		s_boarder[s] = 0
		s_bd_wait[s] = 0
		s_join[s] = -1
		s_jw[s] = 0
		return
	if k_on[s] != 0:
		_deck_close(s)
	if t >= 0 and k_on[t] != 0:
		_deck_close(t)
	s_grap[s] = -1
	s_boarder[s] = 0
	s_bd_wait[s] = 0
	if t >= 0:
		s_grap[t] = -1
		s_boarder[t] = 0
		s_bd_wait[t] = 0


## Prize p is taken by ship c's side: a prize crew goes across.
func _capture(p: int, c: int) -> void:
	_ungrapple(c)
	u_state[p] = S_TAKEN
	s_by[p] = u_side[c]
	s_end_t[p] = tick
	s_sail[p] = 0
	s_burn[p] = 0
	s_douse[p] = 0
	var pc := clampi(s_crew[c] / 8, 1, 40)
	s_crew[c] = maxi(s_crew[c] - pc, 1)
	s_crew[p] = pc
	s_troops[p] = 0
	s_mode[c] = M_FREE
	s_tgt[c] = -1
	stats["captured"] = int(stats["captured"]) + 1
	_event(EV_TAKEN, c, 0, p, 0, 0)
	_shock(p, 10)


## N3b: the deck melee between boarder s and target t is decided.
func _deck_result(s: int, t: int, won: int, crew_a: int, crew_b: int) -> void:
	if t < 0 or t >= n_units or s_grap[s] != t or s_boarder[s] == 0 or s_bd_wait[s] == 0:
		return  # (only a boarding waiting for an outside melee, scenario "deck" 1)
	s_crew[s] = clampi(crew_a, 0, s_crew[s])
	s_crew[t] = clampi(crew_b, 0, s_crew[t])
	s_bd_wait[s] = 0
	if won != 0:
		_capture(t, s)
	else:
		_ungrapple(s)
		s_mor[s] -= 25
		_event(EV_REPELLED, s, 0, t, 0, 0)


## N3b hook: the grappled pairs waiting for a deck melee (scenario "deck"):
## [{boarder, target, sides, crews, troops, quality}].
func deck_request() -> Array:
	var out: Array = []
	for s in n_units:
		if s_grap[s] >= 0 and s_boarder[s] != 0 and s_bd_wait[s] != 0:
			var t := s_grap[s]
			out.append({"boarder": s, "target": t, "sides": [u_side[s], u_side[t]], "crews": [s_crew[s], s_crew[t]],
				"troops": [s_troops[s], s_troops[t]], "quality": [s_bq[s], s_bq[t]],
				"ships": [str(ST.row(s_type[s])["key"]), str(ST.row(s_type[t])["key"])]})
	return out


# ---------------------------------------------------------------- gunnery ---

func shot_range(s: int, shot: int) -> int:
	var r := ST.stat(s_type[s], "range")
	if shot == ST.SHOT_CHAIN:
		r = r * ST.CHAIN_RANGE_PCT / 100
	elif shot == ST.SHOT_GRAPE:
		r = r * ST.GRAPE_RANGE_PCT / 100
	if wx_sight > 0 and r > wx_sight:
		r = wx_sight  # (the weather: no further than the lookouts see)
	return r


## Reload speed per mille (the gun crews: MEN_PER_GUN a gun on both sides).
func _crew_rate(s: int) -> int:
	var need := maxi(ST.stat(s_type[s], "guns") * ST.MEN_PER_GUN * 2, 1)
	return clampi(s_crew[s] * 1000 / need, 150, 1000)


func guns_working(s: int) -> int:
	var gn := ST.stat(s_type[s], "guns")
	return maxi(gn * (40 + 60 * s_hull[s] / s_hull0[s]) / 100, 1 if s_hull[s] > 0 else 0)


## (2026-11-12) The broadsides of a tick are fired together: every ship's
## reload, target and guns are read before any shot of the tick lands, then
## the broadsides land in index order (a ship sunk by an earlier one of the
## tick is not hit again). The lower index used to fire first with a full
## crew and hull while the other answered with what was left (a mirrored
## frigate duel: the first-listed won 62 %).
func _gunnery() -> void:
	var fire := PackedInt32Array()   # ship, side, target, guns working
	var gm := _grap_sides()
	for s in ordr:
		if u_state[s] != S_SAIL or ST.stat(s_type[s], "guns") == 0 or s_douse[s] != 0:
			continue  # (dousing: the gun crews are at the buckets; loaded guns keep their load)
		var rate := _crew_rate(s)
		for k in 2:
			var i := s * 2 + k
			if s_rl[i] > 0:
				s_rl[i] = maxi(s_rl[i] - rate, 0)
				continue
			if (gm[s] >> k) & 1 != 0 or decided_tick >= 0:
				continue  # (2026-11-16) only the broadside on the grappled side is silent
			var t := _pick_target(s, k)
			if t >= 0:
				fire.append_array(PackedInt32Array([s, k, t, guns_working(s)]))
	for j in range(0, fire.size(), 4):
		if u_state[fire[j + 2]] != S_SUNK:
			_broadside(fire[j], fire[j + 1], fire[j + 2], fire[j + 3])


## (2026-11-16, the free broadside) Per ship, the broadsides lying against a
## grappled ship: bit k (0 port, 1 starboard) set when a ship grappled to
## her or she to it lies on that side (the bearing of its centre off her
## heading). Every grapple marks both ships; a ship boarded on both sides
## has both bits.
func _grap_sides() -> PackedInt32Array:
	var gm := PackedInt32Array()
	gm.resize(n_units)
	for a in ordr:
		var b := s_grap[a]
		if b < 0 or b >= n_units or s_boarder[a] == 0:
			continue
		gm[a] |= 1 << grap_side(a, b)
		gm[b] |= 1 << grap_side(b, a)
	return gm


## The side of ship s (0 port, 1 starboard) that ship o lies on.
func grap_side(s: int, o: int) -> int:
	return 1 if FM.angle_diff(heading(s), FM.atan2_a(s_y[o] - s_y[s], s_x[o] - s_x[s])) >= 0 else 0


## (2026-11-16, the dead zone) Ship s's great guns cannot bear on ship t: t
## is inside s's dead zone (ST.dead_zone_m by the two deck classes; a tall
## ship onto a low craft), centre to centre.
func under_guns(s: int, t: int) -> bool:
	var dz := ST.dead_zone_m(s_type[s], s_type[t])
	if dz <= 0 or ST.stat(s_type[s], "guns") == 0:
		return false
	var lim := dz * U
	var dx := s_x[t] - s_x[s]
	var dy := s_y[t] - s_y[s]
	return absi(dx) < lim and absi(dy) < lim and FM.approx_len(dx, dy) < lim


## (2026-11-16) Every SMALL_ARMS_TICKS: a ship with a dead zone fires her
## crew's muskets and rail swivels at the enemy craft inside it (sailing,
## not grappled): ST.SMALL_ARMS_PM per mille of her crew x her kit's shot %
## (half while she is grappled, a quarter dousing), shared over them in
## index order, the remainder a roll. It costs the craft men (troops and
## crew in proportion) and a little morale, never hull.
func _small_arms() -> void:
	for s in ordr:
		if u_state[s] != S_SAIL or ST.deck(s_type[s]) == ST.DECK_LOW or s_crew[s] <= 0:
			continue
		var tg: Array[int] = []
		for t in ordr:
			if u_side[t] != u_side[s] and u_state[t] == S_SAIL and s_grap[t] < 0 and under_guns(s, t):
				tg.append(t)
		if tg.is_empty():
			continue
		var pw := s_crew[s] * s_ck_shot[s] * ST.SMALL_ARMS_PM
		if s_grap[s] >= 0:
			pw = pw * ST.SMALL_ARMS_GRAP_PCT / 100
		if s_douse[s] != 0:
			pw = pw / 4
		if wx_rl != 0 and s_ck_pw[s] != 0:
			pw = pw * 100 / (100 + wx_rl)  # (the weather: muskets and swivels fire slower in rain and snow)
		if wx_spr != 0:
			pw = pw * 100 / (100 + wx_spr)  # (... and every shot scatters wider)
		pw /= tg.size()
		for t in tg:
			var men := (pw + _roll(100000)) / 100000
			stats["small_arms"] = int(stats["small_arms"]) + 1
			if men <= 0:
				continue
			var before := s_crew[t] + s_troops[t]
			_lose_men(t, men)
			var lost := before - s_crew[t] - s_troops[t]
			s_kills[s] += lost
			stats["small_arms_men"] = int(stats["small_arms_men"]) + lost
			s_mor[t] -= maxi(lost * 100 / maxi(s_crew0[t], 1), 1)
			s_hit_t[t] = tick
			_event(EV_SMALL_ARMS, s, 0, t, lost, 0)


## The target for ship s's broadside k (0 port, 1 starboard): the ordered
## one when it bears, else (fire at will) the nearest enemy in the arc and
## in range of the loaded shot, not masked by a friend.
func _pick_target(s: int, k: int) -> int:
	var h := heading(s)
	var arc := (h - 256 if k == 0 else h + 256) & FM.ANGLE_MASK
	var rng := shot_range(s, s_ld[s * 2 + k]) * U
	var best := -1
	var bd := 1 << 40
	for t in ordr:
		if u_side[t] == u_side[s] or u_state[t] != S_SAIL:
			continue
		var dx := s_x[t] - s_x[s]
		var dy := s_y[t] - s_y[s]
		if absi(dx) > rng or absi(dy) > rng:
			continue
		var d := FM.approx_len(dx, dy)
		if d > rng:
			continue
		if absi(FM.angle_diff(arc, FM.atan2_a(dy, dx))) > ARC:
			continue
		if t != s_tgt[s] and s_fire[s] == 0:
			continue
		if under_guns(s, t):
			continue  # (2026-11-16) under her guns: they cannot be depressed onto her
		var score := d
		if t == s_tgt[s]:
			score -= 1 << 30
		elif s_lit[t] >= 0 and d < 300 * U:
			score -= 1 << 29  # a fire ship bearing down: everything at her
		if score < bd and not _masked(s, t, d):
			bd = score
			best = t
	return best


## A friendly ship lies in the line of fire from s to t (d: distance).
func _masked(s: int, t: int, d: int) -> bool:
	var bt := FM.atan2_a(s_y[t] - s_y[s], s_x[t] - s_x[s])
	for f in ordr:
		if f == s or u_side[f] != u_side[s] or u_state[f] == S_SUNK or u_state[f] == S_FLED:
			continue
		var dx := s_x[f] - s_x[s]
		var dy := s_y[f] - s_y[s]
		var df := FM.approx_len(dx, dy)
		if df >= d or df < 5 * U:
			continue
		var half := (ST.stat(s_type[f], "len") / 2 + 4) * U
		var ang := absi(FM.angle_diff(bt, FM.atan2_a(dy, dx)))
		# The friend's half-length subtends about half / df radians.
		if ang * df < half * 163:
			return true
	return false


func _broadside(s: int, k: int, t: int, guns: int) -> void:
	var i := s * 2 + k
	var shot := s_ld[i]
	var ty := s_type[s]
	var tt := s_type[t]
	var d := FM.approx_len(s_x[t] - s_x[s], s_y[t] - s_y[s]) / U
	var rng := maxi(shot_range(s, shot), 1)
	var size := 50 + ST.stat(tt, "len") * 50 / 40
	var p := 88 * size / 100 * (100 - 70 * mini(d, rng) / rng) / 100 * s_q[s] / 100
	if shot == ST.SHOT_GRAPE:
		p = p * 120 / 100
	p = clampi(p, 3, 95)
	var hits := 0
	for n in guns:
		if _roll(100) < p:
			hits += 1
	# Raking: from ahead of her bow or astern, down her length.
	var asp := absi(FM.angle_diff(heading(t), FM.atan2_a(s_y[s] - s_y[t], s_x[s] - s_x[t])))
	var rake := asp < 90 or asp > FM.ANGLE_HALF - 90
	var w := ST.stat(ty, "gun")
	var hull0 := s_hull[t]
	var men := 0
	match shot:
		ST.SHOT_ROUND:
			s_hull[t] -= hits * w
			men = hits * (w + 2) / 5
			for n in hits:
				if s_burn[t] == 0 and _roll(1000) < FIRE_PM * (4 if ST.is_fire(tt) else 1):
					_ignite(t, FIRE_START)
			s_rig[t] -= hits * w / 4
		ST.SHOT_CHAIN:
			s_rig[t] -= hits * w * 2
			s_hull[t] -= hits
			men = hits / 3
			stats["chain"] = int(stats["chain"]) + 1
		_:
			men = hits * (w / 4 + 1)
			s_rig[t] -= hits
			stats["grape"] = int(stats["grape"]) + 1
	if rake:
		# Down her length: round shot 2 x the slaughter, chain 1.5, grape 1.6.
		men = men * [20, 15, 16][shot] / 10
		stats["rakes"] = int(stats["rakes"]) + 1
	men += _roll(hits + 1) if hits > 0 else 0
	s_rig[t] = maxi(s_rig[t], 0)
	var before := s_crew[t] + s_troops[t]
	_lose_men(t, men)
	var lost := before - s_crew[t] - s_troops[t]
	s_kills[s] += lost
	s_hull[t] = maxi(s_hull[t], 0)
	# Morale: the share of hull and men lost, raking, a hit at all.
	if hits > 0:
		var dm := (hull0 - s_hull[t]) * 100 / s_hull0[t] / 2 + lost * 150 / maxi(s_crew0[t], 1) + (3 if rake else 0) + 1
		s_mor[t] -= dm
		s_hit_t[t] = tick
	if s_hull[t] == 0:
		_sink(t)
	s_rl[i] = ST.stat(ty, "reload") * 10 * 1000 * (100 + wx_rl) / 100
	s_ld[i] = s_shot[s]
	stats["broadsides"] = int(stats["broadsides"]) + 1
	if lt_t0 < 0:
		lt_t0 = tick
	if _lt_line(s):
		lt_fx[u_side[s]] = 1
		if lt_t1 < 0 and lt_fx[0] != 0 and lt_fx[1] != 0:
			lt_t1 = tick
	stats["hits"] = int(stats["hits"]) + hits
	_event(EV_BROADSIDE, s, k, t, hits, shot)


func _sink(s: int) -> void:
	if u_state[s] == S_SUNK:
		return
	if s_grap[s] >= 0:
		_ungrapple(s_grap[s] if s_boarder[s] == 0 else s)
	u_state[s] = S_SUNK
	s_end_t[s] = tick
	s_spd[s] = 0
	s_burn[s] = 0
	s_douse[s] = 0
	s_fsg[s] = -1
	stats["sunk"] = int(stats["sunk"]) + 1
	_event(EV_SINK, s, 0, -1, 0, 0)
	_shock(s, 12)


## Friends of ship s within 500 m lose heart.
func _shock(s: int, n: int) -> void:
	for f in ordr:
		if f != s and u_side[f] == u_side[s] and u_state[f] == S_SAIL:
			if FM.approx_len(s_x[f] - s_x[s], s_y[f] - s_y[s]) < 500 * U:
				s_mor[f] -= n


# ------------------------------------------------------------ fire, morale ---

func _fires() -> void:
	for s in ordr:
		if s_burn[s] == 0:
			s_douse[s] = 0
			continue
		if u_state[s] == S_SUNK or u_state[s] == S_FLED:
			s_burn[s] = 0
			s_douse[s] = 0
			continue
		if ST.is_fire(s_type[s]):
			_fireship_burn(s)
			continue
		# The fire grows; the crew fight it (by their share of a full crew).
		# (2026-11-26, the weather) In rain (tier 2+) it grows Wx.burn_pct % as fast (the roll is always drawn).
		var grow := FIRE_GROW + _roll(FIRE_GROW_ROLL + 1)
		if wx_on != 0:
			grow = grow * Wx.burn_pct(wx_t) / 100
		s_burn[s] += grow
		s_burn[s] -= fire_fight(s)
		if s_burn[s] <= 0:
			s_burn[s] = 0
			stats["fire_out"] = int(stats["fire_out"]) + 1
			if s_douse[s] != 0:
				s_douse[s] = 0  # (out: back to the guns)
				stats["douse_out"] = int(stats["douse_out"]) + 1
			continue
		s_burn[s] = mini(s_burn[s], FIRE_MAX)
		s_hull[s] = maxi(s_hull[s] - maxi(s_hull0[s] * s_burn[s] / FIRE_HULL, 1), 0)
		if s_hull[s] == 0:
			stats["fire_sunk"] = int(stats["fire_sunk"]) + 1
			_sink(s)
			continue
		if s_burn[s] > MAG_LV and _roll(1000) < (s_burn[s] - MAG_LV) / MAG_DIV:
			_blast(s)


## Intensity a second ship s's crew beat her fire down by: FIRE_FIGHT x the
## crew's share of a full crew, DOUSE_FIGHT_PCT % of that while dousing.
func fire_fight(s: int) -> int:
	var f := FIRE_FIGHT * mini(s_crew[s], s_crew0[s]) / maxi(s_crew0[s], 1)
	return f * DOUSE_FIGHT_PCT / 100 if s_douse[s] != 0 else f


## The Douse order for ship s (on 1 / 0): on only while she burns (not a fire
## ship); off at any time.
func _set_douse(s: int, on: int) -> void:
	if on == 0:
		s_douse[s] = 0
		return
	if s_burn[s] == 0 or ST.is_fire(s_type[s]) or s_douse[s] != 0:
		return
	s_douse[s] = 1
	stats["douse"] = int(stats["douse"]) + 1


## A burning fire ship (a second): she burns down; the ship she is grappled
## to burns the harder for it; sparks catch ships close by.
func _fireship_burn(s: int) -> void:
	if s_lit[s] < 0:
		_light(s)  # (a shot into her combustibles)
	s_burn[s] = FIRE_MAX
	s_hull[s] = maxi(s_hull[s] - maxi(s_hull0[s] * FS_BURN_PCT / 100, 1), 0)
	var o := s_fsg[s]
	if o >= 0:
		if u_state[o] == S_SUNK or u_state[o] == S_FLED or tick - s_fs_t[s] >= FS_STICK_TICKS:
			s_fsg[s] = -1
		else:
			_ignite(o, mini(maxi(s_burn[o], 1) + FS_FEED, FIRE_MAX))
	for o2 in ordr:
		if o2 == s or o2 == o or u_state[o2] == S_SUNK or u_state[o2] == S_FLED or s_lit[o2] >= 0:
			continue
		var r := (FS_SPREAD_M + (ST.stat(s_type[s], "len") + ST.stat(s_type[o2], "len")) / 2) * U
		var dx := s_x[o2] - s_x[s]
		var dy := s_y[o2] - s_y[s]
		if absi(dx) > r or absi(dy) > r or FM.approx_len(dx, dy) > r:
			continue
		if _roll(100) < FS_SPREAD_PCT:
			stats["fs_spread"] = int(stats["fs_spread"]) + 1
			_ignite(o2, 150)
	if s_hull[s] == 0:
		_sink(s)


## The magazine goes up: she is gone, her neighbours scorched (and fired).
func _blast(s: int) -> void:
	s_blown[s] = 1
	stats["blown"] = int(stats["blown"]) + 1
	_event(EV_BLAST, s, 0, -1, 0, 0)
	s_hull[s] = 0
	s_crew[s] = s_crew[s] / 10
	s_troops[s] = s_troops[s] / 10
	_sink(s)
	for f in ordr:
		if f == s or u_state[f] == S_SUNK or u_state[f] == S_FLED:
			continue
		var d := FM.approx_len(s_x[f] - s_x[s], s_y[f] - s_y[s]) / U
		if d >= BLAST_M:
			continue
		s_hull[f] = maxi(s_hull[f] - 140 * (BLAST_M - d) / BLAST_M, 0)
		_lose_men(f, s_crew[f] * (BLAST_M - d) / BLAST_M / 6)
		s_mor[f] -= 20
		if _roll(100) < 50:
			_ignite(f, BLAST_FIRE)
		if s_hull[f] == 0:
			_sink(f)


func _morale() -> void:
	if decided_tick >= 0:
		return
	# (2026-11-26) Every ship's choice is made on the same second's state, then the colours come down together:
	# one by one, a ship that struck first was no longer an enemy near the next (who then fought on), and her
	# friends' shock counted before theirs were judged.
	var one := dbg_off & 4 != 0
	var down: Array[int] = []
	for s in ordr:
		if u_state[s] != S_SAIL:
			continue
		if tick - s_hit_t[s] > 80 and s_mor[s] < 100:
			s_mor[s] += 1
		if s_grap[s] >= 0 or s_lit[s] >= 0:
			continue  # (a deck fight decides itself; a lit fire ship has nobody aboard)
		var crew_pct := s_crew[s] * 100 / maxi(s_crew0[s], 1)
		var hull_pct := s_hull[s] * 100 / s_hull0[s]
		var near := _enemy_within(s, 400)
		if s_mor[s] <= 0 or (near and (crew_pct < 18 or (hull_pct < 12 and s_rig[s] * 100 / s_rig0[s] < 25))):
			if one:
				_strike_or_light(s)
			else:
				down.append(s)
	for s in down:
		_strike_or_light(s)


func _strike_or_light(s: int) -> void:
	if ST.is_fire(s_type[s]) and _can_light():
		_light(s)  # (a fire ship's volunteers never strike: they fire her)
	else:
		_strike(s)


func _enemy_within(s: int, m: int) -> bool:
	for e in ordr:
		if u_side[e] != u_side[s] and u_state[e] == S_SAIL and s_lit[e] < 0:
			if FM.approx_len(s_x[e] - s_x[s], s_y[e] - s_y[s]) < m * U:
				return true
	return false


func _strike(s: int) -> void:
	if s_grap[s] >= 0:
		_ungrapple(s_grap[s] if s_boarder[s] == 0 else s)
	u_state[s] = S_STRUCK
	s_end_t[s] = tick
	s_sail[s] = 0
	s_mode[s] = M_FREE
	stats["struck"] = int(stats["struck"]) + 1
	_event(EV_STRIKE, s, 0, -1, 0, 0)
	_shock(s, 8)


# ----------------------------------------------------------------- decide ---

func fighting(side: int) -> int:
	var n := 0
	for s in ordr:
		if u_side[s] == side and u_state[s] == S_SAIL and s_lit[s] < 0:
			n += 1
	return n


## Fighting power left on a side (hull x guns of its fighting ships, by
## their crews).
func power(side: int) -> int:
	var p := 0
	for s in ordr:
		if u_side[s] == side and u_state[s] == S_SAIL and s_lit[s] < 0:
			p += (_guns_eq(s) * 10 + s_hull[s] / 10) * (s_hull[s] * 100 / s_hull0[s] + s_crew[s] * 100 /
				maxi(s_crew0[s], 1)) / 200
	return p


func _decide() -> void:
	if decided_tick >= 0:
		if ended == 0 and tick >= decided_tick + END_TICKS:
			ended = 1
		return
	var f0 := fighting(0)
	var f1 := fighting(1)
	var w := -1
	if f0 == 0 or f1 == 0:
		w = 0 if f0 > 0 else 1
	elif tick >= time_limit:
		w = 0 if power(0) > power(1) else 1
		if fl_on[w] == 1 and fl_on[1 - w] != 1:
			w = 1 - w  # (a fleet in flight does not hold the field)
			stat_fl[3] += 1
	if w < 0:
		return
	winner = w
	decided_tick = tick
	for s in ordr:
		if u_state[s] == S_STRUCK and u_side[s] != w:
			u_state[s] = S_TAKEN
			s_by[s] = w
			_event(EV_TAKEN, -1, 0, s, 0, 0)
		elif u_state[s] == S_STRUCK:
			u_state[s] = S_SAIL  # her own side held the field: the colours go up again
			s_mode[s] = M_FREE
			s_mor[s] = maxi(s_mor[s], 40)
		if s_grap[s] >= 0 and s_boarder[s] != 0 and s_join[s] < 0:
			_ungrapple(s)  # (joiners cast off with their first boarder)


# ------------------------------------------------------- the flight rule ---

## Damage side `side` has taken so far (1000 = one ship's hull or crew): hull
## and crew lost by share, and a ship struck or taken counts 1000 more.
func _fl_damage(side: int) -> int:
	var d := 0
	for s in ordr:
		if u_side[s] != side or ST.is_fire(s_type[s]):
			continue
		d += (s_hull0[s] - s_hull[s]) * 1000 / maxi(s_hull0[s], 1) + (s_crew0[s] - s_crew[s]) * 1000 / maxi(s_crew0[s], 1)
		if u_state[s] == S_STRUCK or u_state[s] == S_TAKEN:
			d += 1000
	return d


## Fighting strength of side `side` (the flight rule): guns x hull % x the
## share of the guns her crew can serve, over its ships still fighting.
func _fl_strength(side: int) -> int:
	var p := 0
	for s in ordr:
		if u_side[s] == side and u_state[s] == S_SAIL and s_lit[s] < 0 and not ST.is_fire(s_type[s]):
			var cr := _crew_rate(s)
			if ST.is_galley(s_type[s]):
				cr = clampi(s_crew[s] * 1000 / maxi(s_crew0[s], 1), 150, 1000)
			p += _guns_eq(s) * (s_hull[s] * 100 / s_hull0[s]) * cr / 1000
	return p


## True if ship s can sail away (the flight rule): fighting, not grappled,
## not a fire ship, her rigging FL_RIG_PCT % or more (dismasted: she fights on).
func _fl_can_run(s: int) -> bool:
	return u_state[s] == S_SAIL and s_grap[s] < 0 and s_lit[s] < 0 and not ST.is_fire(s_type[s]) \
			and s_rig[s] * 100 / s_rig0[s] >= FL_RIG_PCT


## An enemy of side `side` within m metres of one of its fighting ships.
func _fl_near(side: int, m: int) -> bool:
	for s in ordr:
		if u_side[s] == side and u_state[s] == S_SAIL and _enemy_within(s, m):
			return true
	return false


## (2026-11-12) True if the battle AI's side `side` may turn away (a ship
## or the fleet): after FL_EARLY_TICKS, or sooner once its fighting strength
## is under FL_FULL_PCT % of its start (fl_s0).
func _may_flee(side: int) -> bool:
	return tick >= FL_EARLY_TICKS or _fl_strength(side) * 100 < fl_s0[side] * FL_FULL_PCT


## The battle AI's fleet judgement (every FL_EVERY ticks): the damage
## samples for the trend (the last FL_HIST, 2 minutes), then for each AI
## side: fleeing, it rallies when no enemy came within FL_RALLY_M for
## FL_RALLY_TICKS, or withdraws after FL_CAP_TICKS with no enemy within
## FL_CLEAR_M; else it flees when its fighting strength is under its
## skill's SEA_FLEE_RATIO % of the enemy's and it took more damage than it
## dealt in the last 2 minutes (FL_TREND_MIN at least); with half its ships
## crippled or taken, under that ratio + FL_CRIP_ADD and losing the same way.
func _fleet_judge() -> void:
	var slot := (tick / FL_EVERY) % FL_HIST
	var now := [_fl_damage(0), _fl_damage(1)]
	var taken := [int(now[0]) - fl_hist[slot], int(now[1]) - fl_hist[FL_HIST + slot]]
	fl_hist[slot] = int(now[0])
	fl_hist[FL_HIST + slot] = int(now[1])
	var f0 := 0 if dbg_off & 16 != 0 else _first_side()
	for j in 2:
		var side := f0 ^ j
		if ai_sides[side] == 0:
			continue
		if fl_on[side] == 2:
			# Rallied and holding: until an enemy comes within FL_HOLD_M, at most HOLD_TICKS.
			if _fl_near(side, FL_HOLD_M) or tick - fl_t[side] >= HOLD_TICKS:
				fl_on[side] = 0
			continue
		if fl_on[side] == 1:
			_fl_fleeing(side, now)
			continue
		var mine := _fl_strength(side)
		var theirs := _fl_strength(1 - side)
		if mine <= 0 or theirs <= 0:
			continue
		var losing := int(taken[side]) >= FL_TREND_MIN and int(taken[side]) > int(taken[1 - side])
		var ratio := mine * 100 / theirs
		var tot := 0
		var crip := 0
		for s in ordr:
			if u_side[s] != side or ST.is_fire(s_type[s]) or u_state[s] == S_FLED:
				continue
			tot += 1
			if u_state[s] != S_SAIL or s_rig[s] * 100 / s_rig0[s] < 25 or s_hull[s] * 100 / s_hull0[s] < 30 \
					or s_crew[s] * 100 / maxi(s_crew0[s], 1) < 30:
				crip += 1
		var lim: int = SEA_FLEE_RATIO[ai_skill[side]]
		var spent := mine * 100 < fl_s0[side] * FL_SPENT_PCT
		if losing and spent and _may_flee(side) and (ratio < lim or (crip * 2 >= tot and ratio < lim + FL_CRIP_ADD)):
			fl_on[side] = 1
			fl_t[side] = tick
			fl_far[side] = -1
			stat_fl[0] += 1
			_fl_send(side)


## The fleeing fleet of side `side`: every ship that can sail away runs.
func _fl_send(side: int) -> void:
	for s in ordr:
		if u_side[s] == side and _fl_can_run(s) and s_mode[s] != M_FLEE:
			s_mode[s] = M_FLEE
			s_ffl[s] = 1
			s_flee_x[s] = -1
			s_sail[s] = 2


func _fl_fleeing(side: int, now: Array) -> void:
	_fl_send(side)  # (a ship whose boarding ended runs too)
	if _fl_near(side, FL_RALLY_M):
		fl_far[side] = -1
	elif fl_far[side] < 0:
		fl_far[side] = tick
	if fl_far[side] >= 0 and tick - fl_far[side] >= FL_RALLY_TICKS:
		# The pursuit broke off: the fleet rallies and holds; the trend starts afresh.
		fl_on[side] = 2
		fl_t[side] = tick
		fl_far[side] = -1
		stat_fl[1] += 1
		for k in FL_HIST:
			fl_hist[k] = int(now[0])
			fl_hist[FL_HIST + k] = int(now[1])
		for s in ordr:
			if u_side[s] == side and s_ffl[s] != 0:
				s_ffl[s] = 0
				if u_state[s] == S_SAIL and s_mode[s] == M_FLEE:
					s_mode[s] = M_FREE
					s_sail[s] = 0
		return
	if tick - fl_t[side] >= FL_CAP_TICKS and not _fl_near(side, FL_CLEAR_M):
		# Out of reach long enough: the fleet has withdrawn.
		stat_fl[2] += 1
		for s in ordr:
			if u_side[s] == side and u_state[s] == S_SAIL and s_grap[s] < 0 and s_mode[s] == M_FLEE:
				u_state[s] = S_FLED
				s_end_t[s] = tick
				stats["fled"] = int(stats["fled"]) + 1
				_event(EV_FLED, s, 0, -1, 0, 0)


## Where a ship fleeing with her fleet runs (the flight rule): of 16
## headings she can sail, the one whose way off the field she reaches
## soonest (her drive there, by her polar) before the nearest enemy can,
## with clear water all the way (else the longest run).
func _escape_goal(s: int) -> void:
	if ST.is_galley(s_type[s]) and _galley_flee(s):
		return
	var xm := s_x[s] / U
	var ym := s_y[s] / U
	var best_x := 0
	var best_y := 0
	var found := false
	var bv := -(1 << 40)
	for k in 16:
		var h := (k * 64) & FM.ANGLE_MASK
		var dr := drive(s, h)
		var c := FM.cos_a(h)
		var sn := FM.sin_a(h)
		var l := 1 << 20
		if c > 0:
			l = mini(l, (field_w + 60 - xm) * 4096 / c)
		elif c < 0:
			l = mini(l, (xm + 60) * 4096 / -c)
		if sn > 0:
			l = mini(l, (field_h + 60 - ym) * 4096 / sn)
		elif sn < 0:
			l = mini(l, (ym + 60) * 4096 / -sn)
		var ex := xm + _r12(c * l)
		var ey := ym + _r12(sn * l)
		var dmin := 1 << 30
		for e in ordr:
			if u_side[e] != u_side[s] and u_state[e] == S_SAIL and s_lit[e] < 0:
				dmin = mini(dmin, FM.approx_len(ex * U - s_x[e], ey * U - s_y[e]) / U)
		var v := dmin - l * 100 / dr
		# Land between her and the edge (a coast along it): no way out there.
		var run := _clear_run(s, h, maxi(l - 60, 40), true)
		if run < l - 60:
			v -= (1 << 20) - run
		if v > bv:
			bv = v
			best_x = ex
			best_y = ey
			found = true
	if not found:
		_flee_goal(s)
		return
	s_flee_x[s] = best_x * U
	s_flee_y[s] = best_y * U


# --------------------------------------------------------------------- AI ---

## The battle AI's decision for ship s (see the header).
func _think(s: int) -> void:
	if s_lit[s] < 0 and not ST.is_fire(s_type[s]):
		_think_douse(s)
	if s_grap[s] >= 0 or s_lit[s] >= 0:
		return
	if ST.is_fire(s_type[s]):
		_think_fire(s)
		return
	var crew_pct := s_crew[s] * 100 / maxi(s_crew0[s], 1)
	var hull_pct := s_hull[s] * 100 / s_hull0[s]
	if s_mode[s] == M_FLEE:
		return
	if fl_on[u_side[s]] == 2:
		s_mode[s] = M_FREE  # (rallied: hove to, holding, till the enemy comes; _fleet_judge)
		s_sail[s] = 0
		return
	var mine := power(u_side[s])
	var theirs := power(1 - u_side[s])
	var outgunned := theirs > mine * 3 and (hull_pct < 60 or crew_pct < 60)
	if (((hull_pct < 28 or crew_pct < 32 or s_mor[s] < 22) and theirs * 10 > mine * 12) or outgunned) \
			and _may_flee(u_side[s]):
		s_mode[s] = M_FLEE
		s_flee_x[s] = -1
		s_sail[s] = 2
		return
	# (2026-11-13) A light ship of a fleet with a line: held on her station behind it until the lines are engaged;
	# released, hurt, she goes back there while a fresh enemy line ship bears on her.
	var lt := lt_on[s] != 0 and _lt_has_line(u_side[s])
	var held := lt and _lt_held(u_side[s])
	var hurt := lt and (hull_pct < LT_BAR or crew_pct < LT_BAR)
	if lt and not held and hurt and _lt_threat(s) and _lt_station(s):
		return
	# (2026-11-16, the dead zone) A tall ship with a low enemy craft coming close turns her broadside on it and
	# keeps under way (the engage rule opens the range inside her preferred one): it must not reach her side.
	if KEEP_OFF and ST.deck(s_type[s]) == ST.DECK_TALL and ST.stat(s_type[s], "guns") > 0:
		var lw := _low_threat(s)
		if lw >= 0:
			s_mode[s] = M_ENGAGE
			s_tgt[s] = lw
			s_fire[s] = 1
			s_shot[s] = ST.SHOT_ROUND
			s_sail[s] = 2
			return
	# Target: near and weak; keep the current one unless another is much better.
	# (R1) A light galley (no ram, no corvus) passes over ships of more than
	# twice her hull unless crippled or her side outnumbers theirs two to one.
	var galley := ST.is_galley(s_type[s])
	var light := galley and ST.stat(s_type[s], "ram") == 0 and ST.stat(s_type[s], "corvus") == 0
	var swarm := light and fighting(u_side[s]) >= 2 * fighting(1 - u_side[s])
	var canoe_s := ST.stat(s_type[s], "canoe") != 0
	# (Joint boarding) The side's free dugout pack: its boarding strength (fire rows and lit hulls aside).
	var pack := 0
	if canoe_s:
		for f in ordr:
			if u_side[f] == u_side[s] and u_state[f] == S_SAIL and s_grap[f] < 0 and s_lit[f] < 0 \
					and ST.stat(s_type[f], "canoe") != 0 and not ST.is_fire(s_type[f]):
				pack += s_crew[f] * s_bq[f] / 100 + s_troops[f] * 12 / 10
	var best := -1
	var bs := 1 << 40
	var cur_score := 1 << 40
	for t in ordr:
		if u_side[t] == u_side[s] or u_state[t] != S_SAIL or s_lit[t] >= 0:
			continue
		var d := FM.approx_len(s_x[t] - s_x[s], s_y[t] - s_y[s]) / U
		var sc := d + s_hull[t] * 300 / s_hull0[t]
		if canoe_s:
			# (Native vessels) A dugout picks the ship her boarders can carry: the fewest defenders, not the weakest hull.
			var dfn := s_crew[t] * s_bq[t] / 100 + s_troops[t] * 12 / 10
			sc = d + dfn * 6 + (1 << 32)
			# (Joint boarding, 2026-11-01) The pack goes for the most guns it can carry together (its dugouts already
			# grappled to her count in), ties by distance; none it can carry: the fewest defenders, as above.
			var pk := pack
			for f in ordr:
				if s_grap[f] == t and u_side[f] == u_side[s] and ST.stat(s_type[f], "canoe") != 0:
					pk += s_crew[f] * s_bq[f] / 100 + s_troops[f] * 12 / 10
			if pk * 100 >= dfn * DECK_BONUS_PCT / 100 * CANOE_PACK_PCT:
				sc = d - ST.stat(s_type[t], "guns") * maxi(ST.stat(s_type[t], "gun"), 1) * 100000
		if not canoe_s and not galley and _boarded_by_friends(s, t):
			sc -= PACK_JOIN  # (2026-11-16, the boarding pack) friends board her: go in with them
		if lt:
			var fresh := _lt_fresh(s, t)
			if held:
				# Held: only an enemy of at most twice her broadside in her own range (she is found), nothing else.
				if _bw(t) > 2 * _bw(s) or d > shot_range(s, ST.SHOT_ROUND):
					continue
			elif fresh:
				# Released: a fresh line ship only while ours engage her (she comes for her stern), never hurt.
				if hurt or not _lt_busy(t):
					continue
				sc += LT_FRESH_COST
			elif s_grap[t] >= 0 or s_hull[t] * 2 < s_hull0[t]:
				sc -= LT_PREY
		if light:
			var crip_t := s_hull[t] * 100 / s_hull0[t] < 40
			if not crip_t and not swarm and s_hull0[t] > 2 * s_hull0[s]:
				continue
			if crip_t:
				sc -= 300
		if t == s_tgt[s]:
			cur_score = sc
		if sc < bs:
			bs = sc
			best = t
	if best < 0 and lt and not held and not hurt:
		# Released with no prey: a struck enemy close by is a prize for the taking.
		var pz := -1
		var pd := LT_PRIZE_M * U
		for t in ordr:
			if u_side[t] != u_side[s] and u_state[t] == S_STRUCK and s_grap[t] < 0:
				var dp := FM.approx_len(s_x[t] - s_x[s], s_y[t] - s_y[s])
				if dp < pd:
					pd = dp
					pz = t
		if pz >= 0:
			s_mode[s] = M_BOARD
			s_tgt[s] = pz
			s_sail[s] = 2
			return
	if best < 0 and lt and _lt_station(s):
		return
	if best < 0:
		s_mode[s] = M_FREE
		if light and _nearest_enemy(s) >= 0 and _may_flee(u_side[s]):
			# (R1) Nothing a light galley can take on: she keeps clear, off the field.
			s_mode[s] = M_FLEE
			s_flee_x[s] = -1
			s_sail[s] = 2
		return
	if s_tgt[s] >= 0 and cur_score < (1 << 40) and cur_score <= bs + 150:
		best = s_tgt[s]
	var t2 := best
	var dist := FM.approx_len(s_x[t2] - s_x[s], s_y[t2] - s_y[s]) / U
	# Board when much stronger in men (and close, or she is crippled).
	var my_b := s_crew[s] * s_bq[s] / 100 + s_troops[s] * 12 / 10
	var her_b := (s_crew[t2] * s_bq[t2] / 100 + s_troops[t2] * 12 / 10) * DECK_BONUS_PCT / 100
	# Friends already going for her board with us (a swarm of sloops).
	# (Native vessels, 2026-11-01) A dugout counts every free dugout of her side as going in with her: the
	# canoes close and board together rather than trade shots with a swivel (docs/design/sea.md "Native vessels").
	var canoe := ST.stat(s_type[s], "canoe") != 0
	for f in ordr:
		if f != s and u_side[f] == u_side[s] and u_state[f] == S_SAIL and s_tgt[f] == t2 \
				and (s_mode[f] == M_BOARD or s_grap[f] == t2):
			my_b += s_crew[f] * s_bq[f] / 100 + s_troops[f] * 12 / 10
	if not canoe and not galley and (s_crew[s] * _deck_pct(s) / 100 + s_troops[s]) * 100 \
			< (s_crew[t2] + s_troops[t2]) * DECK_BREAK_ATT:
		my_b += _pack_free(s, t2)  # (2026-11-16) a ship that would be thrown back alone counts her pack

	var crippled := s_rig[t2] * 100 / s_rig0[t2] < 40 or s_spd[t2] < _vmax(t2) / 4
	var runs := s_mode[t2] == M_FLEE and s_spd[t2] * 10 >= s_spd[s] * 9
	if galley and ST.stat(s_type[s], "corvus") != 0 and not runs and tick - s_cv_t[s] >= CORVUS_COOL:
		my_b = 1 << 30  # (R1) the corvus: she closes and boards (not while it is hauled up after a repulse)
	if my_b * 100 > her_b * (CANOE_BOARD_PCT if canoe else BOARD_PCT) and not runs and (dist < 260 or crippled or ST.stat(s_type[s], "oars") != 0):
		if s_mode[s] != M_BOARD or s_tgt[s] != t2:
			s_mode[s] = M_BOARD
			s_tgt[s] = t2
		return
	if s_mode[s] != M_ENGAGE or s_tgt[s] != t2:
		s_mode[s] = M_ENGAGE
		s_tgt[s] = t2
	s_fire[s] = 1
	if galley:
		if s_sail[s] == 0:
			s_sail[s] = 1  # (the stroke is set by the run: _ram_heading)
		return
	# Full sail in the fight (battle sail only slowed her: flight rule pass); close to the enemy, battle
	# sail with land close ahead.
	s_sail[s] = 1 if dist < 320 and _clear_run(s, heading(s), SEA_ROOM_M, true) < SEA_ROOM_M else 2
	# Shot: chain to cripple a ship it means to board, else round. (No grape: a broadside loaded with
	# grape cannot fire beyond its short range, and the probe's AI lost more with it at any range.)
	if s_bq[s] >= 110 and s_rig[t2] * 100 / s_rig0[t2] > 50 and my_b * 100 > her_b * 90 \
			and dist < shot_range(s, ST.SHOT_CHAIN) * 105 / 100:
		s_shot[s] = ST.SHOT_CHAIN
	else:
		s_shot[s] = ST.SHOT_ROUND


## (2026-11-16, the dead zone) The nearest low enemy craft (sailing, not
## grappled, not a lit fire hull) within LOW_KEEP_M of tall ship s that her
## great guns would lose: -1 none.
func _low_threat(s: int) -> int:
	var best := -1
	var bd := LOW_KEEP_M * U
	for t in ordr:
		if u_side[t] == u_side[s] or u_state[t] != S_SAIL or s_grap[t] >= 0 or s_lit[t] >= 0:
			continue
		if ST.dead_zone_m(s_type[s], s_type[t]) <= 0:
			continue
		var dx := s_x[t] - s_x[s]
		var dy := s_y[t] - s_y[s]
		if absi(dx) > bd or absi(dy) > bd:
			continue
		var d := FM.approx_len(dx, dy)
		if d < bd:
			bd = d
			best = t
	return best


## (2026-11-16, the boarding pack) A friend of s is boarding t or going to.
func _boarded_by_friends(s: int, t: int) -> bool:
	for f in ordr:
		if f != s and u_side[f] == u_side[s] and u_state[f] == S_SAIL and s_tgt[f] == t \
				and (s_mode[f] == M_BOARD or s_grap[f] == t):
			return true
	return false


## (2026-11-16, the boarding pack) The boarding strength of the free friends
## of gunned sailing ship s that would board t with her: sailing, not
## grappled, not boarding another ship, not fleeing, not a fire row, a
## galley or a light ship held behind the line, within PACK_M of t.
func _pack_free(s: int, t: int) -> int:
	var sum := 0
	var lim := PACK_M * U
	for f in ordr:
		if f == s or u_side[f] != u_side[s] or u_state[f] != S_SAIL or s_grap[f] >= 0 or s_lit[f] >= 0:
			continue
		if ST.is_fire(s_type[f]) or ST.is_galley(s_type[f]) or s_mode[f] == M_FLEE or s_mode[f] == M_BOARD:
			continue
		if lt_on[f] != 0 and _lt_held(u_side[f]):
			continue
		var dx := s_x[f] - s_x[t]
		var dy := s_y[f] - s_y[t]
		if absi(dx) > lim or absi(dy) > lim or FM.approx_len(dx, dy) > lim:
			continue
		sum += s_crew[f] * s_bq[f] / 100 + s_troops[f] * 12 / 10
	return sum


## (2026-11-16, the boarding pack) Boarder s of the battle AI waits outside
## t's great guns' reach for the pack's last ship (a friend boarding t, not
## yet alongside, within PACK_M + her range of t, PACK_WAIT_M farther off
## than s) while s's own boarding party would be thrown back alone.
func _pack_wait(s: int, t: int, d: int) -> bool:
	if ai_sides[u_side[s]] == 0 or ST.is_galley(s_type[s]):
		return false
	var reach := shot_range(t, ST.SHOT_ROUND) if ST.stat(s_type[t], "guns") > 0 else 0
	if d < reach or d > reach + 150:
		return false
	var mine := s_crew[s] * _deck_pct(s) / 100 + s_troops[s]
	if mine * 100 >= (s_crew[t] + s_troops[t]) * DECK_BREAK_ATT:
		return false
	for f in ordr:
		if f == s or u_side[f] != u_side[s] or u_state[f] != S_SAIL or s_grap[f] >= 0 or s_mode[f] != M_BOARD \
				or s_tgt[f] != t:
			continue
		var df := FM.approx_len(s_x[f] - s_x[t], s_y[f] - s_y[t]) / U
		if df > d + PACK_WAIT_M and df < reach + PACK_M:
			return true
	return false


# ------------------------------------------ light ships behind the line ---
# (2026-11-13) The owner found ships fleeing early frustrating; with straight
# sailing a whole fleet arrived at once and a light ship met two or three
# broadsides in her first minute and struck. The AI holds its light ships
# (a broadside under LT_PCT % of her fleet's heaviest and LT_ENEMY_PCT % of
# the enemy's: sloops and brigantines beside frigates, a frigate beside a
# ship of the line) on a station behind its line, out of the enemy line's
# range, until the lines are engaged (LT_SETTLE after a line ship of each
# side has fired, at once if a ship of her line is worn, LT_WAIT after the
# battle's first broadside at the latest, or when a line is gone); then
# she picks damaged, grappled and light prey over fresh line ships, comes
# for a line ship's stern, and when hurt keeps off fresh line ships that
# bear on her. Galleys, dugouts and fire ships keep their own rules; only
# AI sides (_think); a fleet with no line (all light) fights as before.

## A gunned sailing row's broadside weight (guns x shot); 0 for the rows
## this rule leaves alone (galleys, dugouts, fire ships, the unarmed).
func _bw(s: int) -> int:
	var ty := s_type[s]
	if ST.is_galley(ty) or ST.is_fire(ty) or ST.stat(ty, "canoe") != 0 or ST.stat(ty, "oars") != 0:
		return 0
	return ST.stat(ty, "guns") * ST.stat(ty, "gun")


## Ship s is of her fleet's line (gunned, not light).
func _lt_line(s: int) -> bool:
	return lt_on[s] == 0 and _bw(s) > 0


func _lt_setup() -> void:
	lt_on = PackedInt32Array()
	lt_on.resize(n_units)
	lt_on.fill(0)
	lt_fx = PackedInt32Array([0, 0])
	lt_t0 = -1
	lt_t1 = -1
	var top := PackedInt32Array([0, 0])
	for s in ordr:
		top[u_side[s]] = maxi(top[u_side[s]], _bw(s))
	for s in ordr:
		var w := _bw(s)
		var sd := u_side[s]
		if w > 0 and w * 100 < top[sd] * LT_PCT and w * 100 < top[1 - sd] * LT_ENEMY_PCT:
			lt_on[s] = 1


## Side `side`'s light ships are still held: not LT_SETTLE since the lines
## exchanged fire (nor, once they have, a ship of her line worn under
## LT_FRESH %), not LT_WAIT since the first broadside, and a line ship
## (gunned, not light, not fleeing) fights on each side.
func _lt_held(side: int) -> bool:
	if lt_t0 >= 0 and tick - lt_t0 >= LT_WAIT:
		return false
	if lt_t1 >= 0 and tick - lt_t1 >= LT_SETTLE:
		return false
	var mine := false
	var theirs := false
	var worn := false
	for f in ordr:
		if u_state[f] == S_SAIL and s_mode[f] != M_FLEE and _lt_line(f):
			if u_side[f] == side:
				mine = true
				worn = worn or s_hull[f] * 100 < s_hull0[f] * LT_FRESH or s_crew[f] * 100 < maxi(s_crew0[f], 1) * LT_FRESH
			else:
				theirs = true
	# Engaged and a ship of her line already worn (under LT_FRESH % hull or crew): she is needed now.
	return mine and theirs and not (lt_t1 >= 0 and worn)


## A line ship of side `side` fights (not fleeing).
func _lt_has_line(side: int) -> bool:
	for f in ordr:
		if u_side[f] == side and u_state[f] == S_SAIL and s_mode[f] != M_FLEE and _lt_line(f):
			return true
	return false


## Enemy ship t is busy with our line: she engages or boards a line ship of
## ours, or one engages or boards her.
func _lt_busy(t: int) -> bool:
	var o := s_tgt[t]
	if o >= 0 and u_side[o] != u_side[t] and _lt_line(o) and (s_mode[t] == M_ENGAGE or s_mode[t] == M_BOARD):
		return true
	for f in ordr:
		if u_side[f] != u_side[t] and s_tgt[f] == t and u_state[f] == S_SAIL and _lt_line(f) \
				and (s_mode[f] == M_ENGAGE or s_mode[f] == M_BOARD):
			return true
	return s_grap[t] >= 0


## Enemy t is a fresh line ship to light ship s: twice her broadside or
## more, LT_FRESH % hull and crew or more, not grappled.
func _lt_fresh(s: int, t: int) -> bool:
	return _bw(t) > 2 * _bw(s) and s_grap[t] < 0 and s_hull[t] * 100 >= s_hull0[t] * LT_FRESH \
			and s_crew[t] * 100 >= maxi(s_crew0[t], 1) * LT_FRESH


## A fresh enemy line ship bears on s: s within its round-shot range + 20 m
## and in the arc of one of its broadsides.
func _lt_threat(s: int) -> bool:
	for t in ordr:
		if u_side[t] == u_side[s] or u_state[t] != S_SAIL or not _lt_fresh(s, t):
			continue
		var dx := s_x[s] - s_x[t]
		var dy := s_y[s] - s_y[t]
		if FM.approx_len(dx, dy) > (shot_range(t, ST.SHOT_ROUND) + 20) * U:
			continue
		var b := FM.atan2_a(dy, dx)
		var h := heading(t)
		if absi(FM.angle_diff((h - 256) & FM.ANGLE_MASK, b)) <= ARC or absi(FM.angle_diff((h + 256) & FM.ANGLE_MASK, b)) <= ARC:
			return true
	return false


## Send light ship s to her station behind her line (false: no line ship
## of hers fights, or no enemy: she is left to the usual rules). The
## stations: LT_BACK_M behind the line's middle, away from the enemy's
## middle, spread evenly along the line's front (at least LT_SPREAD_M
## apart) with the light ships in the order they lie across it (no two
## courses to them cross).
func _lt_station(s: int) -> bool:
	var side := u_side[s]
	var lx := 0
	var ly := 0
	var ln := 0
	var near := -1
	var nd := 1 << 40
	for f in ordr:
		if u_side[f] == side and u_state[f] == S_SAIL and _lt_line(f) and s_mode[f] != M_FLEE:
			lx += s_x[f] / U
			ly += s_y[f] / U
			ln += 1
			var d := FM.approx_len(s_x[f] - s_x[s], s_y[f] - s_y[s])
			if d < nd:
				nd = d
				near = f
	var ex := 0
	var ey := 0
	var en := 0
	for e in ordr:
		if u_side[e] != side and u_state[e] == S_SAIL and s_lit[e] < 0:
			ex += s_x[e] / U
			ey += s_y[e] / U
			en += 1
	if ln == 0 or en == 0:
		return false
	lx /= ln
	ly /= ln
	ex /= en
	ey /= en
	var away := FM.atan2_a(ly - ey, lx - ex)
	if lx == ex and ly == ey:
		away = (heading(near) + FM.ANGLE_HALF) & FM.ANGLE_MASK
	var ca := FM.cos_a(away)
	var sa := FM.sin_a(away)
	# Across the line (p) and along the way away from the enemy (q), metres.
	var pmin := 1 << 30
	var pmax := -(1 << 30)
	var qs := 0
	var m := 0
	var k := 0
	var ps := _r12((s_y[s] / U) * ca - (s_x[s] / U) * sa)
	for f in ordr:
		if u_side[f] != side or u_state[f] != S_SAIL or s_mode[f] == M_FLEE:
			continue
		var pf := _r12((s_y[f] / U) * ca - (s_x[f] / U) * sa)
		if _lt_line(f):
			pmin = mini(pmin, pf)
			pmax = maxi(pmax, pf)
			qs += _r12((s_x[f] / U) * ca + (s_y[f] / U) * sa)
		elif lt_on[f] != 0:
			m += 1
			if pf < ps or (pf == ps and f < s):
				k += 1
	var gq := qs / ln + LT_BACK_M
	var gp := (pmin + pmax) / 2
	if m > 1:
		var width := maxi(pmax - pmin, (m - 1) * LT_SPREAD_M)
		gp = gp - width / 2 + width * k / (m - 1)
	var gx := _r12(gq * ca - gp * sa)
	var gy := _r12(gq * sa + gp * ca)
	# Out of every enemy line ship's reach (one step back for the nearest that is not).
	var short := 0
	for e in ordr:
		if u_side[e] != side and u_state[e] == S_SAIL and _bw(e) > 2 * _bw(s):
			var dd := FM.approx_len(gx - s_x[e] / U, gy - s_y[e] / U)
			short = maxi(short, shot_range(e, ST.SHOT_ROUND) + LT_CLEAR_M - dd)
	if short > 0:
		gx += _r12(ca * short)
		gy += _r12(sa * short)
	gx = clampi(gx, EDGE_M + 20, field_w - EDGE_M - 20)
	gy = clampi(gy, EDGE_M + 20, field_h - EDGE_M - 20)
	var dist := FM.approx_len(gx * U - s_x[s], gy * U - s_y[s]) / U
	s_tgt[s] = -1
	s_fire[s] = 1
	s_shot[s] = ST.SHOT_ROUND
	if dist < 40:
		# On station: her line's heading at battle sail.
		s_mode[s] = M_HEAD
		s_tx[s] = heading(near)
		s_sail[s] = 1
		return true
	s_mode[s] = M_GOTO
	s_tx[s] = gx * U
	s_ty[s] = gy * U
	s_sail[s] = 2 if dist > 120 else 1
	return true


# ---------------------------------------------------------- galleys (R1) ---

## The row's guns, or for a galley (and, 2026-11-01, a native dugout) what stands for them in the fleet's
## strength (power, the flight rule): her ram, marines and boarders.
func _guns_eq(s: int) -> int:
	var ty := s_type[s]
	if not ST.is_galley(ty) and ST.stat(ty, "canoe") == 0:
		return ST.stat(ty, "guns")
	return (ST.stat(ty, "ram") + ST.stat(ty, "marines") * 2 + ST.stat(ty, "crew") * ST.stat(ty, "board") / 100) / 20


## The dash meter of every galley: it drains a tenth of a second a tick at
## ramming speed and refills DASH_FILL a second off it; empty, she drops to cruise.
func _stroke() -> void:
	for s in ordr:
		var dm := ST.stat(s_type[s], "dash") * 10
		if dm <= 0:
			continue
		if s_sail[s] == 2 and s_dash[s] > 0 and u_state[s] == S_SAIL and s_grap[s] < 0 and tick - s_ram_t[s] >= RAM_BACK:
			s_dash[s] -= 1
		elif tick % 10 == 0:
			s_dash[s] = mini(s_dash[s] + DASH_FILL, dm)
		if s_dash[s] == 0 and s_sail[s] == 2:
			s_sail[s] = 1  # (the rowers are spent)


## The stroke of a galley on a run: ramming speed when `close` and the
## meter allows (a run under way, or a meter above a third), else cruise.
func _run_stroke(s: int, close: bool) -> void:
	var dm := ST.stat(s_type[s], "dash") * 10
	if close and s_dash[s] > 0 and (s_sail[s] == 2 or s_dash[s] * 3 > dm):
		s_sail[s] = 2
	else:
		s_sail[s] = 1


## Where ship t will be when ship s (d metres off) reaches her: [x, y].
func _lead_point(s: int, t: int, d: int) -> Array:
	var cruise := maxi(_vmax(s) * CRUISE_PCT / 100, 1)
	var lead := clampi(d * U / maxi(s_spd[s], cruise), 0, 80)
	var th := heading(t)
	return [s_x[t] + _r12(FM.cos_a(th) * s_spd[t]) * lead, s_y[t] + _r12(FM.sin_a(th) * s_spd[t]) * lead]


## A ram ship engaging t: set up SETUP_M off the beam of t she is on, then
## (fresh, the ram ready) run in at a right angle to her keel, dashing the
## last RUN_M m; faster than her, for her stern quarter (the diekplous).
func _ram_heading(s: int, t: int) -> int:
	var d := FM.approx_len(s_x[t] - s_x[s], s_y[t] - s_y[s]) / U
	var lp := _lead_point(s, t, d)
	var px: int = lp[0]
	var py: int = lp[1]
	var th := heading(t)
	var ct := FM.cos_a(th)
	var st := FM.sin_a(th)
	var rx := (s_x[s] - px) / U
	var ry := (s_y[s] - py) / U
	var along := _r12(rx * ct + ry * st)
	var across := _r12(ry * ct - rx * st)
	var sg := 1 if ry * ct - rx * st >= 0 else -1
	if ry * ct - rx * st == 0 and dbg_side & 1 == 0:
		# (2026-11-26, the side edge) On her keel line (dead ahead or astern of her: two fleets meeting square on):
		# either beam serves; not always her starboard, the side away from the nearest hull (_free_hand).
		sg = _free_hand(s, px, py, th)
	var acr := absi(across)
	var half := ST.stat(s_type[t], "len") / 2
	var aim := 0
	if s_spd[t] > 100 and s_spd[t] * 10 < _vmax(s) * 9:
		aim = -half / 2  # (the diekplous: for her stern quarter)
	var ax := px + _r12(ct * aim) * U
	var ay := py + _r12(st * aim) * U
	var fresh := s_dash[s] > 0 and (s_sail[s] == 2 or s_dash[s] * 3 > ST.stat(s_type[s], "dash") * 10)
	if tick - s_ram_t[s] >= RAM_COOL and fresh and acr >= 10 and absi(along - aim) * 10 <= acr * 7 + half * 10 \
			and d < SETUP_M * 2:
		_run_stroke(s, d - ST.stat(s_type[s], "len") / 2 <= RUN_M)
		return FM.atan2_a(ay - s_y[s], ax - s_x[s])
	s_sail[s] = 1
	var gx := clampi(ax + _r12(-st * sg * SETUP_M) * U, EDGE_M * U, (field_w - EDGE_M) * U)
	var gy := clampi(ay + _r12(ct * sg * SETUP_M) * U, EDGE_M * U, (field_h - EDGE_M) * U)
	return FM.atan2_a(gy - s_y[s], gx - s_x[s])


func _nearest_enemy(s: int) -> int:
	var best := -1
	var bd := 1 << 40
	for e in ordr:
		if u_side[e] != u_side[s] and u_state[e] == S_SAIL and s_lit[e] < 0:
			var d := FM.approx_len(s_x[e] - s_x[s], s_y[e] - s_y[s])
			if d < bd:
				bd = d
				best = e
	return best


## A galley flees straight away from the nearest enemy, to the edge 60 m
## past it (false: no enemy, the usual goal).
func _galley_flee(s: int) -> bool:
	var e := _nearest_enemy(s)
	if e < 0:
		return false
	var h := FM.atan2_a(s_y[s] - s_y[e], s_x[s] - s_x[e])
	var xm := s_x[s] / U
	var ym := s_y[s] / U
	var c := FM.cos_a(h)
	var sn := FM.sin_a(h)
	var l := 1 << 20
	if c > 0:
		l = mini(l, (field_w + 60 - xm) * 4096 / c)
	elif c < 0:
		l = mini(l, (xm + 60) * 4096 / -c)
	if sn > 0:
		l = mini(l, (field_h + 60 - ym) * 4096 / sn)
	elif sn < 0:
		l = mini(l, (ym + 60) * 4096 / -sn)
	s_flee_x[s] = (xm + _r12(c * l)) * U
	s_flee_y[s] = (ym + _r12(sn * l)) * U
	return true


## Rams (in _contacts): a ram ship (the ram ready, not grappled) whose bow
## lies inside an enemy's hull, that hull in her bow cone, closing on it at
## RAM_MIN or more, strikes (_ram); the first such enemy in index order.
## The blows are found first and struck after, so two ships ramming each
## other in one tick both strike (no edge to the lower index); bow to bow
## is one blow to both.
func _rams() -> void:
	var hits := PackedInt32Array()
	for a in ordr:
		var ra := ST.stat(s_type[a], "ram")
		if ra <= 0 or u_state[a] != S_SAIL or s_grap[a] >= 0 or tick - s_ram_t[a] < RAM_COOL:
			continue
		var ha := heading(a)
		var hl := ST.stat(s_type[a], "len") * U / 2
		var px := s_x[a] + _r12(FM.cos_a(ha) * hl)
		var py := s_y[a] + _r12(FM.sin_a(ha) * hl)
		for b in ordr:
			if b == a or u_side[b] == u_side[a] or not (u_state[b] == S_SAIL or u_state[b] == S_STRUCK) or s_lit[b] >= 0:
				continue
			var tb := s_type[b]
			var half_b := ST.stat(tb, "len") * U / 2
			var rx := px - s_x[b]
			var ry := py - s_y[b]
			if absi(rx) > half_b + 4 * U or absi(ry) > half_b + 4 * U:
				continue
			var hb := heading(b)
			var cb := FM.cos_a(hb)
			var sb := FM.sin_a(hb)
			var along := _r12(rx * cb + ry * sb)
			var across := _r12(ry * cb - rx * sb)
			if absi(along) > half_b + 2 * U or absi(across) > ST.stat(tb, "beam") * U / 2 + 2 * U:
				continue
			# Her keel abreast of the bow inside the rammer's bow cone.
			var kl := clampi(along, -half_b, half_b)
			var kx := s_x[b] + _r12(cb * kl)
			var ky := s_y[b] + _r12(sb * kl)
			if absi(FM.angle_diff(ha, FM.atan2_a(ky - s_y[a], kx - s_x[a]))) > RAM_CONE:
				continue
			var closing := s_spd[a] - _r12(s_spd[b] * FM.cos_a(hb - ha))
			if closing < RAM_MIN:
				continue
			hits.append_array([a, b, closing])
			break
	for i in range(0, hits.size(), 3):
		var a2 := hits[i]
		var b2 := hits[i + 1]
		if s_ram_t[a2] == tick or u_state[b2] == S_SUNK:
			continue  # (bow to bow: the other's blow was both; she went down to another blow)
		_ram(a2, b2, hits[i + 2])


## Ship a rams ship b closing at `closing`: ram x closing / RAM_DIV hull,
## doubled on her beam; bow to bow (b's heading within RAM_BEAM of the
## reverse of a's and a in b's bow cone) both take half of the heavier ram's
## blow. The blow halves b's way; the rammer (both, bow to bow, when b has a
## ram) backs water.
func _ram(a: int, b: int, closing: int) -> void:
	var ha := heading(a)
	var hb := heading(b)
	var ra := ST.stat(s_type[a], "ram")
	var rb := ST.stat(s_type[b], "ram")
	var kind := 0
	var dmg := ra * closing / RAM_DIV
	var bow := absi(FM.angle_diff(ha, (hb + FM.ANGLE_HALF) & FM.ANGLE_MASK)) < RAM_BEAM \
			and absi(FM.angle_diff(hb, FM.atan2_a(s_y[a] - s_y[b], s_x[a] - s_x[b]))) <= RAM_CONE
	if bow:
		kind = 2
		dmg = maxi(ra, rb) * closing / (RAM_DIV * 2)
	elif absi(absi(FM.angle_diff(ha, hb)) - FM.ANGLE_QUARTER) <= RAM_BEAM:
		kind = 1
		dmg *= 2
	dmg = maxi(dmg, 1)
	s_ram_t[a] = tick
	s_spd[a] = 0
	s_spd[b] = s_spd[b] / 2  # (the blow checks her way)
	if bow:
		s_spd[b] = 0
		if rb > 0:
			s_ram_t[b] = tick
	stats["rams"] = int(stats.get("rams", 0)) + 1
	if kind == 1:
		stats["rams_beam"] = int(stats.get("rams_beam", 0)) + 1
	elif kind == 2:
		stats["rams_bow"] = int(stats.get("rams_bow", 0)) + 1
	_event(EV_RAM, a, kind, b, dmg, closing)
	_ram_hit(b, dmg)
	if bow:
		_ram_hit(a, dmg)


func _ram_hit(t: int, dmg: int) -> void:
	if u_state[t] == S_SUNK:
		return
	var h0 := s_hull[t]
	s_hull[t] = maxi(s_hull[t] - dmg, 0)
	s_mor[t] -= (h0 - s_hull[t]) * 100 / s_hull0[t] / 2 + 2
	s_hit_t[t] = tick
	if s_hull[t] == 0:
		_sink(t)


## The corvus (in _contacts, after the boarders): a corvus ship within
## grapple reach of an enemy (firing at will, or her ordered target) at a
## relative speed up to CORVUS_REL drops it and boards at once.
func _corvus() -> void:
	for s in ordr:
		if ST.stat(s_type[s], "corvus") == 0 or u_state[s] != S_SAIL or s_grap[s] >= 0 or s_lit[s] >= 0 \
				or tick - s_cv_t[s] < CORVUS_COOL:
			continue
		for t in ordr:
			if u_side[t] == u_side[s] or not (u_state[t] == S_SAIL or u_state[t] == S_STRUCK) or s_grap[t] >= 0 \
					or s_lit[t] >= 0 or ST.is_fire(s_type[t]):
				continue
			if s_fire[s] == 0 and t != s_tgt[s]:
				continue
			var reach := ((ST.stat(s_type[s], "len") + ST.stat(s_type[t], "len")) * 40 / 100 + 8) * U
			var dx := s_x[t] - s_x[s]
			var dy := s_y[t] - s_y[s]
			if absi(dx) > reach or absi(dy) > reach or FM.approx_len(dx, dy) > reach:
				continue
			var vx := _r12(FM.cos_a(heading(s)) * s_spd[s]) - _r12(FM.cos_a(heading(t)) * s_spd[t])
			var vy := _r12(FM.sin_a(heading(s)) * s_spd[s]) - _r12(FM.sin_a(heading(t)) * s_spd[t])
			if FM.approx_len(vx, vy) > CORVUS_REL:
				continue
			_grapple(s, t, 1)
			break


## Shot % of ship s's troops (their kits by share; no kit: ST.DECK_TROOPS).
func _troop_shot(s: int) -> int:
	var sum := 0
	var acc := 0
	for k in TK_MAX:
		var b := (s * TK_MAX + k) * TKP
		if s_tkp[b] > 0 and s_tkp[b + 4] > 0:
			sum += s_tkp[b]
			acc += s_tkp[b] * s_tkp[b + 3]
		elif s_tkp[b] > 0:
			sum += s_tkp[b]
	if sum == 0:
		return int(ST.DECK_TROOPS["shot"])
	return acc / sum


## (2026-11-26, the weather) The % of ship s's missile troops (the kits with a volley, by their % of the troops, as
## _troop_shot weighs them) whose missile is powder; no kit: DECK_TROOPS, muskets (100).
func _troop_pw(s: int) -> int:
	var sum := 0
	var pw := 0
	for k in TK_MAX:
		var b := (s * TK_MAX + k) * TKP
		if s_tkp[b] > 0 and s_tkp[b + 4] > 0:
			sum += s_tkp[b]
			pw += s_tkp[b] * s_tk_pw[s * TK_MAX + k]
		elif s_tkp[b] > 0:
			sum += s_tkp[b]
	if sum == 0:
		return 100
	return pw * 100 / sum


## Galleys' missiles before contact: every `reload` seconds her troops (the
## marines) throw at the nearest enemy within MSL_M (firing at will, or her
## ordered target), killing crew only: troops x shot % x DECK_SHOT_PM / 1000.
func _missiles() -> void:
	if decided_tick >= 0:
		return
	for s in ordr:
		if not ST.is_galley(s_type[s]) or u_state[s] != S_SAIL or s_grap[s] >= 0:
			continue
		if s_msl[s] > 0:
			s_msl[s] -= 1
			continue
		if s_troops[s] <= 0:
			continue
		var best := -1
		var reach := MSL_M if wx_sight <= 0 else mini(MSL_M, wx_sight)  # (the weather: nothing thrown blind)
		var bd := reach * U + 1
		for t in ordr:
			if u_side[t] == u_side[s] or u_state[t] != S_SAIL or s_lit[t] >= 0 or s_grap[t] >= 0:
				continue
			if s_fire[s] == 0 and t != s_tgt[s]:
				continue
			var dx := s_x[t] - s_x[s]
			var dy := s_y[t] - s_y[s]
			if absi(dx) > reach * U or absi(dy) > reach * U:
				continue
			var d := FM.approx_len(dx, dy)
			if d < bd:
				bd = d
				best = t
		if best < 0:
			continue
		var mp := _troop_shot(s) * DECK_SHOT_PM
		if wx_spr != 0:
			mp = mp * 100 / (100 + wx_spr)  # (the weather: wider scatter, fewer hits)
		var kills := mini((s_troops[s] * mp + _roll(1000)) / 1000, s_crew[best])
		s_crew[best] -= kills
		s_kills[s] += kills
		if kills > 0:
			s_mor[best] -= kills * 150 / maxi(s_crew0[best], 1) + 1
			s_hit_t[best] = tick
		s_msl[s] = ST.stat(s_type[s], "reload") * 10
		if wx_rl != 0:
			s_msl[s] = s_msl[s] * (100 + wx_rl * _troop_pw(s) / 100) / 100  # (powder reloads slower; bows do not)
		stats["missiles"] = int(stats.get("missiles", 0)) + 1
		stats["missile_men"] = int(stats.get("missile_men", 0)) + kills
		stats["missile_pm"] = int(stats.get("missile_pm", 0)) + s_troops[s] * mp
		_event(EV_MISSILE, s, 0, best, kills, 0)


## The battle AI's Douse (2026-10-22): with a fire aboard and no enemy about
## to board her (grappled, or one within DOUSE_BOARD_M sailing to board her),
## Easy douses at once; Average when the fire is outgrowing the crew (its
## mean growth over her fight at the current crew share); Skilled when it is
## outgrowing them and no enemy is in either broadside's arc and range, or
## the fire is past 3 / 5 of MAG_LV whatever bears. A boarder coming: back
## to the guns and the deck. Off by itself when the fire is out.
func _think_douse(s: int) -> void:
	if s_burn[s] == 0:
		return
	if _board_threat(s):
		s_douse[s] = 0
		return
	if s_douse[s] != 0:
		return
	var sk := ai_skill[u_side[s]]
	var losing := (FIRE_GROW + FIRE_GROW_ROLL / 2) > fire_fight(s)
	var go := sk == EASY or losing
	if sk == SKILLED and losing and s_burn[s] <= MAG_LV * 3 / 5 and (_pick_target(s, 0) >= 0 or _pick_target(s, 1) >= 0):
		go = false  # (Skilled: the guns first while the magazine is safe)
	if go:
		_set_douse(s, 1)


## An enemy is at ship s: grappled, or one within DOUSE_BOARD_M sailing to board her.
func _board_threat(s: int) -> bool:
	if s_grap[s] >= 0:
		return true
	for e in ordr:
		if u_side[e] == u_side[s] or u_state[e] != S_SAIL or s_mode[e] != M_BOARD or s_tgt[e] != s:
			continue
		var dx := s_x[e] - s_x[s]
		var dy := s_y[e] - s_y[s]
		if absi(dx) < DOUSE_BOARD_M * U and absi(dy) < DOUSE_BOARD_M * U and FM.approx_len(dx, dy) < DOUSE_BOARD_M * U:
			return true
	return false


## The battle AI's fire ship: at the biggest enemy (2026-11-12: on any
## heading; she no longer waits to windward for the wind to serve).
## (2026-11-26, the weather) In rain her crew cannot light her (_can_light): she is not sent. No mark; running with
## her fleet she runs on; else she keeps to the light ships' station behind her line (_lt_station); with no line of
## hers fighting she keeps clear as a light galley does (R1: off the field, once _may_flee), or lies to, sails struck.
func _think_fire(s: int) -> void:
	if not _can_light():
		s_tgt[s] = -1
		if s_mode[s] == M_FLEE or _lt_station(s):
			return
		if _nearest_enemy(s) >= 0 and _may_flee(u_side[s]):
			s_mode[s] = M_FLEE
			s_flee_x[s] = -1
			s_sail[s] = 2
			return
		s_mode[s] = M_FREE
		s_sail[s] = 0
		return
	var best := -1
	var bv := -1
	for t in ordr:
		if u_side[t] == u_side[s] or u_state[t] != S_SAIL or s_lit[t] >= 0 or ST.is_fire(s_type[t]):
			continue
		var v := ST.stat(s_type[t], "guns") * 10 + s_hull[t] / 10
		if v > bv:
			bv = v
			best = t
	if best < 0:
		s_mode[s] = M_FREE
		s_tgt[s] = -1
		return
	if s_mode[s] == M_FIRE and s_tgt[s] == best:
		return
	s_mode[s] = M_FIRE
	s_tgt[s] = best
	s_sail[s] = 2


# ----------------------------------------------------------------- events ---

func _event(k: int, a: int, b: int, c: int, d: int, e: int) -> void:
	var i := ev_n % EV_CAP
	ev_t[i] = tick
	ev_k[i] = k
	ev_a[i] = a
	ev_b[i] = b
	ev_c[i] = c
	ev_d[i] = d
	ev_e[i] = e
	ev_n += 1


# ------------------------------------------------------------- deployment ---
# (2026-11-12) A scenario with "deploy_time" (seconds; -1: no countdown)
# starts in PH_DEPLOY, as the land battle does: nothing moves, fires or
# thinks; each side's ships stand in their start formation (_layout, the
# AI's deployment too) and its players move them inside the side's zone
# (O_PLACE, applied at once) and say they are ready (O_READY). The battle
# starts at tick 0 once every player in dep_need is ready (lockstep keeps
# it: the players taking part) or the countdown runs out; `tick` stays 0
# meanwhile, so the battle's clocks start with the battle. Other orders
# given meanwhile wait for the battle's first step. The zone of a side: its
# end of the layout axis from START_APART_M / 2 off the middle line to
# START_SIDE_M inside the edges ("deploy_zones" [[side, ax, ay, m], ...]
# may give other axes / distances; dep_z). Scenario keys: "deploy_time",
# "deploy_need" (default 1 = player 0, or 0 when both sides are AI).

func _setup_deploy(scn: Dictionary) -> void:
	phase = PH_BATTLE
	dep_on = 0
	dep_ticks = 0
	dep_left = 0
	dep_ready = 0
	dep_need = 0
	var secs := int(scn.get("deploy_time", 0))
	if secs == 0:
		return
	dep_on = 1
	dep_ticks = secs * 10 if secs > 0 else -1
	dep_left = dep_ticks
	dep_need = int(scn.get("deploy_need", 0 if ai_sides[0] != 0 and ai_sides[1] != 0 else 1))
	var zs: Array = scn.get("deploy_zones", []) if scn.get("deploy_zones") is Array else []
	for z in zs:
		if z is Array and (z as Array).size() >= 4:
			var sd := clampi(int(z[0]), 0, 1)
			dep_z[sd * 3] = int(z[1])
			dep_z[sd * 3 + 1] = int(z[2])
			dep_z[sd * 3 + 2] = int(z[3])
	phase = PH_DEPLOY


func _deploy_step() -> void:
	if not pending_orders.is_empty():
		var due: Array = []
		var rest: Array = []
		for o in pending_orders:
			var ty := int(o["type"])
			if ty == O_PLACE or ty == O_READY:
				due.append(o)
			else:
				rest.append(o)
		if not due.is_empty():
			pending_orders = rest
			due.sort_custom(_order_less)
			for o in due:
				_order(o)
	if dep_left > 0:
		dep_left -= 1
	if (dep_ticks >= 0 and dep_left <= 0) or dep_need == 0 or (dep_ready & dep_need) == dep_need:
		phase = PH_BATTLE
		dep_left = 0
		for s in n_units:
			s_want[s] = heading(s)


## Seconds of the countdown left while deploying (-1: no countdown), else 0.
func deploy_secs_left() -> int:
	if phase != PH_DEPLOY:
		return 0
	if dep_ticks < 0:
		return -1
	return (dep_left + 9) / 10


## Metres (x, y) inside side's zone nearest (x, y) (metres).
func deploy_clamp(side: int, x: int, y: int) -> Vector2i:
	var ax := dep_z[side * 3]
	var ay := dep_z[side * 3 + 1]
	var mn := dep_z[side * 3 + 2]
	var sgn := 1 if side == 0 else -1
	var cx := field_w / 2
	var cy := field_h / 2
	var px := x
	var py := y
	var proj := ((px - cx) * ax + (py - cy) * ay) * sgn >> 12
	if proj < mn:
		px += sgn * ax * (mn - proj) >> 12
		py += sgn * ay * (mn - proj) >> 12
		px += sgn * (1 if ax > 0 else (-1 if ax < 0 else 0))
		py += sgn * (1 if ay > 0 else (-1 if ay < 0 else 0))
	return Vector2i(clampi(px, START_SIDE_M, field_w - START_SIDE_M), clampi(py, START_SIDE_M, field_h - START_SIDE_M))


## True if (x, y) (metres) is inside side's zone.
func in_zone(side: int, x: int, y: int) -> bool:
	return deploy_clamp(side, x, y) == Vector2i(x, y)


## The zone of `side` as a polygon (metres; the view draws it): the field
## inside START_SIDE_M cut by the line START_APART_M / 2 off the middle.
func deploy_poly(side: int) -> PackedVector2Array:
	var m := float(START_SIDE_M)
	var pts := PackedVector2Array([Vector2(m, m), Vector2(field_w - m, m), Vector2(field_w - m, field_h - m), Vector2(m, field_h - m)])
	var sgn := 1.0 if side == 0 else -1.0
	var n := Vector2(dep_z[side * 3], dep_z[side * 3 + 1]) / float(FM.TRIG_ONE) * sgn
	var c := Vector2(field_w / 2.0, field_h / 2.0)
	var mn := float(dep_z[side * 3 + 2])
	var out := PackedVector2Array()
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var da := (a - c).dot(n) - mn
		var db := (b - c).dot(n) - mn
		if da >= 0.0:
			out.append(a)
		if (da >= 0.0) != (db >= 0.0):
			out.append(a + (b - a) * (da / (da - db)))
	return out


## O_PLACE: ship s to (x, y) metres inside her side's zone (clamped), on the
## nearest clear water within 200 m with no other hull within 75 % of the
## two lengths (rings of 10 m); facing f (angle) unless -1. Only while
## deploying; a place with no such water near it is refused.
func _place(s: int, x: int, y: int, f: int) -> void:
	if phase != PH_DEPLOY or s < 0 or s >= n_units or u_state[s] != S_SAIL:
		return
	var side := u_side[s]
	var p := deploy_clamp(side, x, y)
	for rr in 21:
		for k in (1 if rr == 0 else 16):
			var a := (k * 64 + (rr % 2) * 32) & FM.ANGLE_MASK
			var q := deploy_clamp(side, p.x + ((FM.cos_a(a) * rr * 10) >> 12), p.y + ((FM.sin_a(a) * rr * 10) >> 12))
			if _place_ok(s, q.x * U, q.y * U):
				s_x[s] = q.x * U
				s_y[s] = q.y * U
				if f >= 0:
					s_h16[s] = (f & FM.ANGLE_MASK) * 16
				s_want[s] = heading(s)
				return


func _place_ok(s: int, x: int, y: int) -> bool:
	if not _clear_area(x, y, START_LAND_M):
		return false
	var ls := ST.stat(s_type[s], "len")
	for o in n_units:
		if o == s or u_state[o] == S_SUNK or u_state[o] == S_FLED:
			continue
		var lim := (ls + ST.stat(s_type[o], "len")) * U * 75 / 100
		var dx := s_x[o] - x
		var dy := s_y[o] - y
		if absi(dx) < lim and absi(dy) < lim and dx * dx + dy * dy < lim * lim:
			return false
	return true


## The places (metres [x, y, facing angle]) of the ships in `list` (side
## `side`) in formation `kind` centred on (x, y) inside the side's zone:
## "abreast" one rank facing the enemy, "ahead" a column across the field
## (parallel to the enemy's front, broadsides toward it), "lines" two ranks
## by class (the start formation's rule, _start_ranks, the light ships behind).
## The view sends one O_PLACE each (the sim clamps and clears them).
func form_places(list: Array, kind: String, side: int, x: int, y: int) -> Array:
	var ax := dep_z[side * 3]
	var ay := dep_z[side * 3 + 1]
	var sgn := 1 if side == 0 else -1
	var face := FM.atan2_a(-sgn * ay, -sgn * ax)
	var out: Array = []
	if list.is_empty():
		return out
	var ranks: Array = []
	if kind == "ahead":
		var mx := 0
		for s: int in list:
			mx = maxi(mx, ST.stat(s_type[s], "len"))
		var gap := mx + 30
		var along := (face + FM.ANGLE_QUARTER) & FM.ANGLE_MASK
		for i in list.size():
			var off := (i * 2 - (list.size() - 1)) * gap / 2
			out.append([x + ((-ay * off) >> 12), y + ((ax * off) >> 12), along])
		return out
	if kind == "abreast":
		ranks = [list.duplicate()]
	else:
		var tiers: Array = [[], []]
		for s: int in list:
			(tiers[0 if _start_tier(s) == 0 else 1] as Array).append(s)
		if (tiers[0] as Array).is_empty() or (tiers[1] as Array).is_empty():
			var all: Array = list.duplicate()
			var h := (all.size() + 1) / 2
			ranks = [all.slice(0, h), all.slice(h)]
			if (ranks[1] as Array).is_empty():
				ranks.pop_back()
		else:
			ranks = tiers
	var dist := 0
	for r in ranks.size():
		var row: Array = ranks[r]
		if r > 0:
			dist += _rank_gap(ranks[r - 1], row)
		var sp := _start_sp(row)
		var stag := (sp / 2) if r % 2 == 1 else 0
		for i in row.size():
			var off := (i * 2 - (row.size() - 1)) * sp / 2 + stag
			# (the ranks behind: away from the enemy, + sgn along the axis)
			out.append([x + ((-ay * off) >> 12) + ((sgn * ax * dist) >> 12), y + ((ax * off) >> 12) + ((sgn * ay * dist) >> 12), face])
	# (in the list's order)
	var by := {}
	var k := 0
	for r in ranks.size():
		for s: int in ranks[r]:
			by[s] = out[k]
			k += 1
	var res: Array = []
	for s: int in list:
		res.append(by[s])
	return res


# ----------------------------------------------------------------- result ---

func is_decided() -> bool:
	return decided_tick >= 0


func result() -> Dictionary:
	var units: Array = []
	var sides: Array = []
	for sd in 2:
		sides.append({"side": sd, "ships": 0, "fighting": 0, "sunk": 0, "taken": 0, "struck": 0, "fled": 0,
			"crew0": 0, "crew": 0, "kills": 0})
	for s in n_units:
		var r := {"unit": s, "side": u_side[s], "ship": str(ST.row(s_type[s])["key"]), "hull": s_hull[s],
			"hull0": s_hull0[s], "crew": s_crew[s], "crew0": s_crew0[s], "rig": s_rig[s], "rig0": s_rig0[s],
			"troops": s_troops[s], "state": u_state[s], "by": s_by[s], "kills": s_kills[s], "blown": s_blown[s],
			"lit": 1 if s_lit[s] >= 0 else 0}
		units.append(r)
		var t: Dictionary = sides[u_side[s]]
		t["ships"] = int(t["ships"]) + 1
		t["crew0"] = int(t["crew0"]) + s_crew0[s]
		t["crew"] = int(t["crew"]) + s_crew[s]
		t["kills"] = int(t["kills"]) + s_kills[s]
		match u_state[s]:
			S_SAIL:
				t["fighting"] = int(t["fighting"]) + 1
			S_SUNK:
				t["sunk"] = int(t["sunk"]) + 1
			S_TAKEN:
				t["taken"] = int(t["taken"]) + 1
			S_STRUCK:
				t["struck"] = int(t["struck"]) + 1
			S_FLED:
				t["fled"] = int(t["fled"]) + 1
	return {"sea": 1, "winner": winner, "decided_tick": decided_tick, "ended": ended, "tick": tick, "units": units,
		"sides": sides}


# --------------------------------------------------------------- snapshot ---

const _SNAP_SKIP := {"g": true, "g_w": true, "g_h": true, "_cpa_d2": true}
const _SNAP_MAGIC := 0x31414553  # "SEA1"


func snapshot() -> PackedByteArray:
	var d := {}
	for p in get_property_list():
		if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var nm: String = p["name"]
		if _SNAP_SKIP.has(nm):
			continue
		d[nm] = get(nm)
	var raw := var_to_bytes(d)
	var z := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	var out := PackedByteArray()
	out.resize(8)
	out.encode_u32(0, _SNAP_MAGIC)
	out.encode_u32(4, raw.size())
	out.append_array(z)
	return out


func restore(blob: PackedByteArray) -> bool:
	if blob.size() < 8 or blob.decode_u32(0) != _SNAP_MAGIC:
		return false
	var raw_size := blob.decode_u32(4)
	if raw_size <= 0 or raw_size > 64 << 20:
		return false
	var raw := blob.slice(8).decompress(raw_size, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != raw_size:
		return false
	var v = bytes_to_var(raw)
	if not (v is Dictionary):
		return false
	var d: Dictionary = v
	for k in ["n_units", "ter_hash", "field_w", "field_h", "seed_value"]:
		if not d.has(k) or int(d[k]) != int(get(k)):
			return false
	var names := {}
	for p in get_property_list():
		if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			names[p["name"]] = true
	for k in d:
		if not names.has(k) or typeof(d[k]) != typeof(get(k)):
			return false
	for k in d:
		set(k, d[k])
	return true


## 32-bit hash of the whole sea battle state.
func state_hash() -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	var head := PackedInt64Array([tick, rng_state, winner, decided_tick, ended, n_units, w_base, w_from, w_goal,
		w_str, ter_hash, time_limit, field_w, field_h, deck_on])
	ctx.update(head.to_byte_array())
	for nm in SHIP_ARRAYS:
		ctx.update((get(nm) as PackedInt32Array).to_byte_array())
	for nm in DECK2_ARRAYS:
		ctx.update((get(nm) as PackedInt32Array).to_byte_array())
	for nm in FIG_ARRAYS:
		ctx.update((get(nm) as PackedInt32Array).to_byte_array())
	ctx.update(s_tkp.to_byte_array())
	ctx.update(s_ld.to_byte_array())
	ctx.update(s_rl.to_byte_array())
	ctx.update(ai_sides.to_byte_array())
	ctx.update(ai_skill.to_byte_array())
	ctx.update(fl_on.to_byte_array())
	ctx.update(fl_t.to_byte_array())
	ctx.update(fl_far.to_byte_array())
	ctx.update(fl_hist.to_byte_array())
	if gal_on != 0:
		for nm in GAL_ARRAYS:
			ctx.update((get(nm) as PackedInt32Array).to_byte_array())
	ctx.update(lt_on.to_byte_array())  # (2026-11-13, light ships behind the line)
	ctx.update(lt_fx.to_byte_array())
	ctx.update(PackedInt64Array([lt_t0, lt_t1]).to_byte_array())
	if wx_on != 0:
		ctx.update(wx_t.to_byte_array())  # (the weather, 2026-11-09: only when some rule applies)
	if dep_on != 0:
		# (2026-11-12) The deployment (battles without one hash as before).
		ctx.update(PackedInt64Array([phase, dep_ticks, dep_left, dep_need, dep_ready]).to_byte_array())
		ctx.update(dep_z.to_byte_array())
	return ctx.finish().decode_u32(0)
