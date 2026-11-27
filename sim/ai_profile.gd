extends RefCounted
## Battle AI profiles (docs/AI.md sections 2, 5 and 7): every threshold,
## think interval, stagger, distance, ratio and target score the battle AI
## (sim/battle_ai.gd) and the settlement AI (sim/siege_ai.gd) decide with,
## as integer knobs per skill level, plus offsets per personality.
##
## A side's knobs are KNOBS[skill] + STYLE[style] (of(sim, side)); the
## scenario carries "ai_skill" and "ai_style" per sim side (BattleSim keeps
## them in ai_skill / ai_style, in state_hash() when not the default).
## Behaviour code reads knobs and never branches on the level: a later level
## changes numbers here, or enables a behaviour by a knob.
##
## Step 1 (October 2026): the AVERAGE column is the AI as it was (every
## value exactly the old constant); every personality offset is 0.
## Step 2 (October 2026): the EASY column (docs/AI.md section 9, "As built:
## Easy"): slower thinking, narrower perception, no terrain sense, no
## pull-outs, no reserve or relief, and the deliberate mistakes (M_*, rolled
## only where the level's MK_BASE + M_* is above 0, so Average and Skilled
## never draw from the RNG for them).
## Step 3 (October 2026): the SKILLED column (docs/AI.md section 11, "As
## built: Skilled"): Average's values where they measured best, plus the
## SK_* behaviours (0 = off for Easy and Average: those levels never run
## them, never draw the RNG for them and keep no Skilled memory, so they
## play and hash exactly as before).
## Integers only (sim units: M = 1024 per metre, ticks of 0.1 s; *_PCT in
## percent of the thing named).
##
## Also here: the indices of the per-competency diagnostic counters
## (BattleSim.stat_aic, per side; never read by the sim or the AI).

const M := 1024

const EASY := 0
const AVERAGE := 1
const SKILLED := 2
const SKILL_NAMES: Array[String] = ["Easy", "Average", "Skilled"]
const CAUTIOUS := 0
const BALANCED := 1
const AGGRESSIVE := 2
const STYLE_NAMES: Array[String] = ["Cautious", "Balanced", "Aggressive"]

# ------------------------------------------------------------ knob ids ---
# Reaction (how often the army and each unit think; how big a change of
# plan is worth a new order).
const ARMY_THINK := 0          # army decisions every this many ticks
const UNIT_THINK := 1          # each unit thinks every this many ticks (staggered by its index)
const REPLAN_DIST := 2         # a move within a third of this of the current one is not re-ordered ...
const REPLAN_FACE := 3         # ... nor one facing within this (1024 = full turn)
# Deployment.
const LINE_GAP := 4            # gap between units in the line
const LINE2_BACK := 5          # second line this far behind the first
const MISSILE_AHEAD := 6       # missile screen this far in front of the line
const MAX_LINE := 7            # foot units in the first line
const WING_GAP := 8            # cavalry wings this far beyond the line (and the bolt throwers)
# Approach and skirmish.
const SKIRMISH_HALT := 9       # the line halts this far from the enemy line to shoot
const ENGAGE_DIST := 10        # lines this close: engage
const ENGAGE_RUSH := 11        # ... or this much further when not halting to shoot
const HALT_SHORT := 12         # the advance stops ENGAGE_DIST less this short of the enemy
const SKIRMISH_TICKS := 13     # skirmish at most this long from deployment (march included)
const SKIRMISH_MISSILE_PCT := 14  # skirmish while our missile power is at least this % of theirs ...
const SKIRMISH_AMMO_PCT := 15  # ... and more than this % of our arrows are left
const SHELLED_TICKS := 16      # "being shelled": hit by artillery within this many ticks
# Engagement and target choice.
const CHARGE_RANGE := 17       # foot run at a target this close
const SPEAR_CAV_R := 18        # spears turn on enemy cavalry this close
# Flanking and the rear.
const PIKE_ALT_PCT := 19       # facing a formed pike front, take another target up to this % as far
const FLANK_OUT := 20          # a flanking unit goes this far beyond the end of the enemy's line
const FLANK_ARRIVE := 21       # arrived at a flank (or detour) point when this close
const FLANK_TIMEOUT := 22      # attack anyway after this many ticks on the way to a flank
# Cavalry.
const CAV_MELEE_TICKS := 23    # cavalry pulls out after this long in melee
const CAV_PULL_DIST := 24      # ... this far
const CAV_PULL_BIAS := 25      # ... biased this much toward our own side of the field
const CAV_PULL_TICKS := 26     # ... and holds again after this long
const CAV_STAGE_TICKS := 27    # charges from a staging point after at most this long
const CAV_RESTAGE_DIST := 28   # a charge into a front that turned its points is broken off beyond this
const CAV_STAGE_OUT := 29      # staging point: this far beyond the target's flank ...
const CAV_STAGE_BACK := 30     # ... and this far back past its rear ranks
const CAV_ARROW_REACT := 31    # waiting cavalry reacts to arrows that hit it within this many ticks
const CAV_SHELL_REACT := 32    # ... and to artillery
const UNPROTECTED := 33        # a unit with no ready melee friend this close is unprotected
const CAV_THREAT := 34         # enemy cavalry this close to our foot threatens our flank
const CAV_SC_ROUTER := 35      # cavalry target scores: routers (once the lines meet)
const CAV_SC_MISSILE := 36     # ... unprotected missile troops
const CAV_SC_MISSILE_FIRE := 37  # ... ditto, shooting at this unit from afar
const CAV_MISSILE_CLOSE := 38  # ... "from afar": further than this (metres)
const CAV_SC_BATTERY := 39     # ... an unguarded battery
const CAV_SC_BATTERY_GUARDED := 40  # ... a guarded battery (once the lines meet)
const CAV_SC_CAV_THREAT := 41  # ... enemy cavalry threatening our flank
const CAV_SC_ENGAGED := 42     # ... an engaged enemy (once the lines meet)
const CAV_SC_ENGAGED_BRACED := 43  # ... ditto, a braced front toward us
const CAV_SC_MISSILE_LATE := 44  # ... protected missile troops (once the lines meet)
const CAV_SC_DIST := 45        # ... less this per metre away
const CAV_SC_UPHILL := 46      # ... less this per 100% of climb (Q12 grade)
const CAV_SC_WOODS_PATH := 47  # ... less this per tree density step along the way
const CAV_SC_WOODS_AT := 48    # ... less this per density step where the target stands
# Missile use.
const MIS_BEHIND := 49         # once the lines meet, archers less than this behind the line ...
const MIS_FALLBACK := 50       # ... fall back this far behind where they are
const SHELTER_CAV_R := 51      # archers / javelins with enemy cavalry this close shelter in woods
# Artillery.
const ART_BACK := 52           # stone throwers stand this far behind the line
const ART_MOVE := 53           # batteries only move for a gain this big ...
const ART_DEPLOY_MOVE := 54    # ... (at deployment: this big)
const GUARD_OUT := 55          # guard post: beside the battery, outward, this far ...
const GUARD_FWD := 56          # ... and this far forward
const GUARD_RANGE := 57        # the guard attacks enemies this close to the battery
const GUARD_MIN_MELEE := 58    # a guard is spared only with this many melee units
const REFILL_SAFE := 59        # a battery refills with no enemy melee unit this close ...
const REFILL_WATCH := 60       # ... and none this close coming for it
const REFILL_LOW_PCT := 61     # refill at or below this % of a full load ...
const REFILL_FULL_PCT := 62    # ... (or below this with no target), stop at this % with a target
const ART_SC_BATTERY := 63     # artillery target score: + this for an enemy battery
const ART_SC_PIKE_PCT := 64    # ... bolts at pikes: this %
const ART_SC_CAV_PCT := 65     # ... cavalry: this %
const ART_SC_STILL_NUM := 66   # ... a standing target: times NUM / DEN
const ART_SC_STILL_DEN := 67
const ART_SC_MOVING_PCT := 68  # ... stones at a moving target: this %
const SIDESTEP := 69           # idle units under artillery fire step this far out of its arc
# Reserves and rotation.
const RETIRE_ALIVE_PCT := 70   # a unit below this % of its men ...
const RETIRE_TICKS := 71       # ... falls back (RETIRE_MORALE) and rejoins after this long
const RETIRE_BACK := 72        # ... this far behind where it is
# Morale.
const RETIRE_MORALE := 73      # ... with morale below this (0..1000)
# Terrain and woods.
const HOLD_DH := 74            # hold when the line stands this far above the enemy ...
const HOLD_TICKS := 75         # ... for at most this long
const HOLD_REACT := 76         # holding foot attack enemies this close
const HOLD_OUTSHOT_PCT := 77   # stop holding when their missile power exceeds ours by this % ...
const HOLD_OUTSHOT_SLACK := 78 # ... plus this many shooters
const HOLD_FIGHT_DIV := 79     # ... or once 1 / this of our foot is fighting
const DETOUR_GRADE := 80       # a steeper final approach (Q12 grade) is avoided ...
const DETOUR_MIN := 81         # ... (its last stretch this long) when the target is at least this far
const DETOUR_LONG := 82        # ... by a detour at most this many tenths as long
const DETOUR_OUT := 83         # ... to a point this far beyond the target's flank
const DETOUR_GENTLE_NUM := 84  # ... climbing less than NUM / DEN of the straight approach
const DETOUR_GENTLE_DEN := 85
const DETOUR_TIMEOUT := 86     # ... attack anyway after this long on the way
const CREST_GAIN := 87         # skirmishing, halt on ground this much higher than the halt line ...
const CREST_REACH := 88        # ... within this of the halt line
const DEPLOY_SHIFT := 89       # deployment may shift this far ...
const DEPLOY_GAIN := 90        # ... to stand this much higher
const DEPLOY_MARGIN := 91      # ... staying this far from the map edge
const RISE_LAT := 92           # missile / artillery slots look this far aside ...
const RISE_FWD := 93           # ... and this far back / forward ...
const RISE_GAIN := 94          # ... for ground this much higher
const RISE_LOF_BONUS := 95     # a bolt spot with a line of fire to the enemy counts this much higher
const LINE_SPAN := 96          # line height: sampled every this far across the line
# Withdrawal (knowing when to quit).
const WD_MIN_TICK := 97        # never withdraw before this tick
const WD_FOE_PCT := 98         # withdraw when our strength is below this % of theirs ...
const WD_START_PCT := 99       # ... or below this % of our own start and below theirs
# Pursuit and discipline.
const MIS_ROUTER_R := 100      # missile troops out of ammunition finish off routers this close
# Sieges, attacking.
const S_BEATEN_PCT := 101      # attackers withdraw below this % of their start (and weaker)
const S_STAGE_OUT := 102       # waiting line from the gate's face
const S_ART_OUT := 103         # batteries' firing line
const S_COVER_OUT := 104       # archers' line
const S_HACK_AFTER := 105      # bombardment ticks before the foot hack anyway
const S_HACKERS := 106         # foot units hacking at the gate
const S_STORM_R := 107         # assault: attack defenders this close
const S_SPREAD := 108          # ... each other unit of ours on a defender counts as this much further
const S_STALL_TICKS := 109     # under S_STALL_PROG defenders killed / gate damage for this long: a stall
const S_STALL_PROG := 110
const S_ASSAULT_ALL := 111     # after this long in the assault every unit goes in
const S_ALLOUT_PCT := 112      # a stall: all out with this % of the defenders' strength off the walls ...
const S_KEEP_PCT := 113        # ... still stalled all out: keep at it with this %, else withdraw
const S_GATE_HP_W := 114       # gate choice: metres per 100 hit points
const S_ART_SPREAD := 115      # batteries this far apart
const S_ART_REACH_PCT := 116   # a battery shoots the citadel's gate within this % of its range ...
const S_ART_CLOSE_PCT := 117   # ... else comes up to this % of its range
const S_HACK_RUN := 118        # hackers run to the gate from further than this
const S_OUTSIDE_R := 119       # waiting foot fight defenders outside the walls this close
const S_FOOT_SPREAD := 120     # waiting foot this far apart
const S_PLAZA_HUNT := 121      # at the contested plaza (its radius + this) hunt defenders anywhere
const S_STORM_RUN := 122       # storming foot run at defenders this close
const S_CIT_HACKERS := 123     # foot units hacking at the citadel's gate
const S_CIT_GATHER := 124      # the rest gather this far before it ...
const S_CIT_SPREAD := 125      # ... this far apart
const S_PLAZA_RUN := 126       # storming foot run to the plaza from further than this
const S_MIS_SPREAD := 127      # covering archers this far apart
const S_MIS_BREACH := 128      # ... in the assault, this far from the breach
const S_OPEN_PCT := 129        # open town: archers stand off at this % of its radius ...
const S_OPEN_OUT := 130        # ... plus this
const S_CAV_OUTSIDE_R := 131   # cavalry rides at defenders outside the walls this close
const S_CAV_WING := 132        # cavalry waits this many metres to the side of the gate ...
const S_CAV_WING_STEP := 133   # ... each further pair this many more
const S_CAV_BACK := 134        # ... and this much further out than the foot
const S_FOOT_ROUTER_R := 135   # pursuit: foot attack routers this close
const S_MIS_ROUTER_R := 136    # ... missile troops out of ammunition
const S_CAV_ROUTER_R := 137    # ... cavalry
# Sieges, defending.
const S_GATE_POST_R := 138     # foot this close inside a gate hold it
const S_GATE_REACT := 139      # gate guards attack attackers this close to the gate
const S_STREET_R := 140        # ... a broken gate: attackers in the town this close
const S_RESERVE_R := 141       # reserves attack attackers inside this close to their post
const S_RESERVE_RUN := 142     # ... running at those this close
const S_CLOSE_R := 143         # close an open gate with attackers this close
const S_OFFWALL_R := 144       # wall units come down with attackers in the town this close
const S_CIT_LOST_R := 145      # attackers this close to the citadel's gate: into the citadel
const S_CIT_SHUT_R := 146      # ... and it is shut with attackers this close
const S_CIT_REACT := 147       # in the citadel, attack attackers within its radius + this
# Step 2 (Easy): behaviours a level switches off, and the deliberate mistakes.
const CLEAR_SPOT := 148        # deployment: cavalry, pikes, batteries in woods look for a clear spot (1) or not (0)
const CAV_STAGE_FRONT := 149   # cavalry goes round a formed, unengaged front (1) or charges it head on (0)
const FLANK_PCT := 150         # % chance a unit facing a pinned pike front goes round to its flank
const WD_EARLY_PCT := 151      # below this % of the enemy's strength, MK_EARLY_WD is rolled (once a battle)
const IDLE_TICKS := 152        # a unit left idle (MK_IDLE) waits this long unless it is attacked
const MK_COOLDOWN := 153       # after a mistake, the side cannot make that mistake again for this long
const S_CIT_OUTNUMBER_PCT := 154  # defenders go into the citadel when the attackers inside the walls exceed this % of them
const MIS_SKIRM := 155         # missile troops are put in skirmish mode (evade charges) (1) or never (0)
const MIS_CLEAN := 156         # missile troops hold fire unless an unengaged enemy is in range (1) or shoot at will (0)
const MK_BASE := 157           # MK_BASE + M_*: % chance of that mistake per roll (0: never rolled)
# Step 3 (Skilled): behaviours a level switches on (0 = off: Easy and
# Average never run them, never draw from the RNG for them and never write
# BattleSim.ai_mem). Ids after the mistakes (MK_BASE + N_MISTAKES = 166).
const SK_MEM := 166            # the side keeps Skilled memory (BattleSim.ai_mem) (1) or none (0)
const SK_ASSIGN := 167         # foot targets come from the army's matchup pass (1) or each unit's nearest (0)
const SK_ASSIGN_REACH := 168   # ... candidates up to this % of the nearest enemy's distance ...
const SK_ASSIGN_SLACK := 169   # ... plus this
const SK_SC_PAIR := 170        # ... score for a second attacker on a target already engaged (concentration)
const SK_SC_MATCH := 171       # ... score for a good matchup (heavy on light, spears on cavalry, foot on missiles)
const SK_SC_BAD := 172         # ... penalty for a bad one (a formed pike front, heavy on unengaged heavy)
const SK_SC_FLANK := 173       # ... for a target engaged by ours that we would hit in the flank or rear
const SK_SC_MORALE := 174      # target scores (foot, cavalry, missiles): per 10 morale under SK_BREAK_MORALE
const SK_BREAK_MORALE := 175   # "near breaking": morale below this
const SK_PULL_READ := 176      # cavalry pulls out of a melee only when not winning it (1) or always (0) ...
const SK_WIN_PCT := 177        # ... winning: the enemy lost at least this % of what it lost since contact
const SK_CAV_RESERVE := 178    # cavalry units held back until the enemy wavers or routs (only counter-charges)
const SK_CAV_PAIR := 179       # cavalry target score for a target another of ours is charging or staging on
const SK_PAIR_WAIT := 180      # ... a staged rider waits at most this long for its partner to arrive
const SK_FOCUS := 181          # missile troops pick one target together (1) or fire at will (0)
const SK_AMMO_KEEP_PCT := 182  # missile troops keep this % of their missiles for routers and riders
const SK_GUARD_CAV_R := 183    # a battery guard joins the fight with no enemy cavalry this close to the battery (0: always guards)
const SK_RESERVE := 184        # foot units held in reserve behind the centre
const SK_RESERVE_BACK := 185   # ... this far behind the line
const SK_ROTATE := 186         # rotation: a relief unit takes over a tired unit's fight (1) or none (0) ...
const SK_ROT_MORALE_PCT := 187 # ... tired: morale below this % of its type's
const SK_ROT_DELAY := 188      # ... the tired unit pulls out this long after the relief engages
const SK_ROT_SAFE_R := 189     # ... unless enemy cavalry is this close
const SK_WAVER_PULL := 190     # own wavering units (morale below this) near a routing friend, not fighting, fall back
const SK_MIS_EARLY_R := 191    # missile troops go back behind the line with enemy foot this close (0: when the lines meet)
const SK_SPEAR_LEAD := 192     # spears watch enemy cavalry where it will be in this many ticks
const SK_ART_PULL := 193       # a battery whose crew is threatened and unguarded pulls back (1) or stays (0)
const SK_CAV_COUNTER := 194    # cavalry counter-charges enemy cavalry engaged with our units (score)
const SK_WD_COVER := 195       # withdrawing in good order: cavalry and missiles cover for this long
const SK_STORM_STAGGER := 196  # sieges, attacking: storming units spread over the streets (1) or all to the plaza (0)
const SK_FEINT := 197          # ... a feint: waiting foot units show at another gate
const SK_WALL_ART := 198       # ... batteries shoot the wall units over the gate before the gate (ticks)
const S_WALL_SHIFT := 199      # sieges, defending: idle wall missile units shift to the stretches by the attacked gate (1; was Skilled's SK_WALL_SHIFT)
const SK_MIS_DOWN_PCT := 200   # ... wall missile units come down when the gate is below this % of its hit points
const SK_BREACH := 201         # ... reserves counter-charge the breach (1)
const SK_SALLY_R := 202        # ... sally against an isolated attacker this close to a gate (0: never)
const SK_MIRROR := 203         # deployment: the spears take the end of the line facing the enemy's riders (1)
const SK_ANCHOR := 204         # deployment: shift the line up to this far aside to rest a flank on woods (0: never)
const SK_SC_UPHILL := 205      # matchup score: less this per % of climb to the target
const SK_SC_STICK := 206       # matchup score for the target the unit already goes for (no flip-flopping)
const SK_SC_COVER := 207       # matchup score for a target none of ours is on yet (pin every enemy first)
# Siege equipment and wall towers (docs/AI.md 13; every level runs them).
const S_LADDER_UNITS := 208    # attacking foot units sent up the ladders (heaviest first)
const S_LADDER_DEF_W := 209    # ... the stretch: metres from the gate plus this many per defender on it
const S_LADDER_AFTER := 210    # ... sent this long into the approach
const S_TOWER_FOCUS := 211     # defending towers pick the ram, batteries, men at the gate or on ladders (1) or fire at will (0)
const S_COUNTER_BAT := 212     # attacking batteries shoot towers this near the gate first (0: never)
const S_ESC_REPLY := 213       # defenders send a foot unit up against ladder men (1) or not (0)
const S_RAM_WAIT := 214        # the ram waits for the gate's towers to be silenced at most this long into the approach
const S_LADDER_WALLS := 215    # with working artillery, ladders only against walls of this level or more (no artillery: any)
# Street fights (docs/AI.md 14; units do not pass through each other).
# Sieges, defending: the layout at the attacked gate (docs/AI.md 16, part 2c;
# ids 216-219 were part 2a's Skilled breach hold, folded into it).
const S_MOUTH := 216           # the foot reserve stacks up in the attacked gate's inner mouth, plaza reserve behind (1) or the old reserves (0)
const S_MOUTH_IN := 217        # ... the front's anchor this far inside the wall's inner face
const S_MOUTH_REACT := 218     # ... units of the stack attack attackers (inside the gate's outer face) this close to their post
const S_GUARD_JOIN := 219      # ... the guards of gates with no attacking foot this near (and not hit) join the stack (0: they stay)
# Siege equipment as objects, shut inner gates (docs/AI.md 15).
const S_LADDER_FOLLOW := 220   # attacking infantry sent up a planted ladder set after its own party
const S_CIT_WAIT := 221        # attackers before a shut gate nobody can hurt wait this far from it
const S_READ_R := 222          # the attacked gate read from the field: attacking foot within this of a gate, batteries' / the ram's / ladders' gate (0: only once it is hit or open)
const S_READ_PCT := 223        # ... once that gate has at least this % of the attackers' strength ...
const S_READ_TICKS := 224      # ... for this long (hit or open: at once)
const S_MOUTH_W := 225         # the stack's front unit stands this wide across the gateway's inner end
const S_PLAZA_REACT := 226     # the plaza reserve attacks attackers within the plaza's radius + this
const S_ROT_PCT := 227         # the front is relieved by the next unit of the stack below this % of its type's morale (0: never)
const S_SHUT_EMPTY := 228      # an open gate with no unit of ours in its mouth is shut, a sally's behind it (1) or only with attackers near (0)
const S_TOKEN_MEN := 229       # a quiet gate keeps a rider as its token, else its guard if at most this many men
const S_MOUTH_FRONTS := 230    # the stack's front: this many units side by side across the gateway's inner end
const S_MOUTH_BACK := 231      # ... standing this much further in while the gate is shut (out of the shots at it)
const S_ROT_LULL := 232        # ... the front is relieved only between waves, not fighting (1), or only while it fights (0)
# Ammunition kinds (docs/AI.md 18): which kind a unit with a special one shoots.
const AK_USE := 233            # the AI switches its units' ammunition kind at all (0: always the standard kind)
const AK_FIRE_WOOD := 234      # fire kinds at wooden targets: batteries, towers, units carrying a ram, ladders or a wagon
const AK_WAVER_PCT := 235      # kinds with fear or fire at units below this % of their type's morale (wavering)
const AK_ARMOUR := 236         # harder-hitting kinds (damage or pierce above standard) at targets with this much armour, and at batteries
const AK_BLAST_MEN := 237      # bursting kinds at units of at least this many men, and at batteries
const AK_FIRE_GATE := 238      # attacking missile units with a fire kind shoot at the attacked gate when in range (0 never)
# Resupply (docs/AI.md 18): the ammunition wagon and foraging.
const WG_BACK := 239           # the wagon stands this far behind the army's centre
const WG_THREAT := 240         # enemy foot or riders this near the wagon: the nearest free melee unit of ours goes for them (0: no guard)
const WG_FLEE := 241           # ... and the wagon draws back from enemies this near
const WG_EMPTY_PCT := 242      # missile units and batteries below this % of their load go to the wagon and refill (0: never)
const WG_RANGE := 243          # ... when a wagon of ours with stock for them is this near
const FORAGE_AI := 244         # an empty missile unit standing in woods, with no wagon in reach and no enemy near, forages (1)
# Camels and elephants (docs/AI.md 19): by the rows' fields (a horse scare,
# a fear aura and a body), never by name.
const CAMEL_HORSE := 245       # a rider with a horse scare (camels) scores enemy horse cavalry this (0: as any rider)
const EL_LINE := 246           # a rider with a fear aura (elephants) scores enemy foot in formation this (0: as any rider)
const EL_PIKE := 247           # ... less this for a pike block or braced spears (Skilled sends them at softer lines)
const EL_NO_STAGE := 248       # ... and charges a front head-on, never riding round to a flank first (1)
const EL_KILL_R := 249         # an amok beast of ours this near a unit of ours: the drivers are told to kill it (0: never)
const EL_GATE := 250           # settlement attackers: beasts batter the attacked gate when they can (walls up to their gate_walls) (1)
const EL_STORM := 251          # ... and go into the streets with the storm (1; 0: they stay outside the walls)
# The general (docs/AI.md 20): a unit whose row has a command aura (cmd_r),
# never by name. Field battles only (the settlement AI uses him as a rider).
const GEN_THINK := 252         # 1: he keeps behind the line and is committed only as below; 0: he fights as any rider (Easy's mistake: he goes in with the first charge)
const GEN_BACK := 253          # his post: this far behind the centre of the main line
const GEN_RALLY_MOR := 254     # a unit of ours below this morale (or routing), not yet within his aura ...
const GEN_RALLY_R := 255       # ... and this near him: he rides to it and stays by it
const GEN_CHARGE_MOR := 256    # an enemy unit below this morale, fighting ours (not a braced front toward him) ...
const GEN_CHARGE_R := 257      # ... and this near him: he charges it (the decisive charge)
const GEN_MELEE := 258         # ... and pulls out of the melee after this long
# War dogs (docs/AI.md 21): handlers (a row with a pack), never by name.
const DOG_R := 259             # handlers release the pack at prey (routers, missile troops, crews, wagons) this near (0: never)
const DOG_ANY := 260           # 1: at the first enemy unit within DOG_R, whatever it is (Easy's mistake)
# Siege towers (docs/AI.md 15): the attackers' rolling towers.
const S_TOWER_FOLLOW := 261    # attacking infantry sent across a planted siege tower after its own crew
const S_TOWER_CREW := 262      # the siege tower goes to the free infantry unit with the most men (1) or the nearest (0: Easy's mistake, it may crawl)
# Field works (docs/AI.md 22): stakes, caltrops and the fortified camp.
const FW_PLACE := 263          # its stakes / caltrops: 0 none placed (Easy), 1 across the centre of the line, 2 before its missile troops and on the flanks
const FW_AHEAD := 264          # stakes this far before the front (caltrops 12 m further)
const FW_CAMP := 265           # a fortified side: 1 man the rampart with missile troops, foot behind the gaps; 0 ignore the works (Easy)
const CAMP_HOLD := 266         # ... and hold the camp at most this long, until a third of the foot fights
# Light artillery (docs/AI.md 15): attacking batteries whose crews carry their
# engines (the row's "carried": scorpions), never by name.
const S_LART_PCT := 267        # they set up at most this % of their range from the attacked gate (0: they stay where they stand, Easy)
const S_LART_WALL_R := 268     # ... and shoot the wall's men within this of that gate, nearest it first (0: the gate)
# Heroes and agents (docs/AI.md 27): the side's characters.
const CH_ATTEMPT := 269        # 1: the assassin makes his attempt on an enemy general within CH_ATTEMPT_R (Skilled); 0 never
const CH_ATTEMPT_R := 270      # ... this near the assassin
const CH_PARLEY_R := 271       # the diplomat parleys a routing enemy unit this near (0: never, Easy)
const CH_BACK := 272           # heroes keep this far behind the unit they go with (the champion: the line's centre)
const CH_SAB_R := 273          # the assassin (not acted yet) sabotages the nearest enemy battery this near him (0: never; Skilled)
const CH_SAB_GUARD := 274      # ... one with no enemy foot this near its engines (unescorted)
# Destruction AI (docs/AI.md 35, 2026-10-23): battering the walls, the
# assault through a breach, the defenders off a battered stretch and out of
# a failing building, the reserve's plug.
const S_BATTER := 275          # 1: attacking batteries batter a wall stretch by the attacked gate until it is breached (0 never: Easy)
const S_BATTER_DMG := 276      # ... only engines doing at least this to a wall a shot (gate hit points; bolts 80 never)
const S_BATTER_PCT := 277      # ... this % of the side's battering batteries (by unit index; the rest shoot the gate)
const S_BATTER_T := 278        # ... at most this long into the approach (ticks), then the gate again
const S_BREACH_UNITS := 279    # the foot units nearest a breach (outside the walls) that go in through it first
const S_WALL_LEAVE_PCT := 280  # defenders leave a stretch battered (hit in the last 10 s) below this % of its hit points (0 never)
const S_RUIN_LEAVE_PCT := 281  # ... and a building held below this % of its hit points, for the nearest cover (0 never)
const S_PLUG := 282            # this many reserve foot units (or the stack's, at a gate still shut) hold each breach's inside edge (0 never)
# Roles step 2 (docs/AI.md 36, 2026-10-23): the AI's use of the role behaviours.
const R_CARACOLE := 283        # 1: the side's caracole riders (pistoleers, cuirassiers, dragoons) caracole on its attack orders; 0: they charge home ("charge" 1)
const R_SK_DRIFT := 284        # 1: the side's skirmishers standing in the Cover stance drift into the trees (BattleSim _skd_ok); 0 never
# Battle AI loose ends after batch 3 (docs/AI.md 39, 2026-10-24).
const CH_PARLEY_BONUS := 285   # 1: the diplomat's parley pick takes a routing unit his row's parley_bonus applies to before a nearer one (0: the nearest)
const R_GREN_SIEGE := 286      # 1: grenade units attacking a town Hold their grenades in the approach, Use now at a shut gate or a held building in reach, else Auto; they go up to a gate being hacked (0: always Auto)
const R_BATTER_BLD := 287      # attacking siege batteries batter (Use now) a held building within this of the storm's route (entry to plaza) when no stretch needs battering (0 never)
const S_PLUG_DEEP := 288       # at a breach in walls this thick or more (WALL_T: walls 3 12 m; Punic walls 2) the last of its plugs stands PLUG_BACK further in, a second line (0 never)
const S_BATTER_OPEN := 289     # 1: the stretch battered must have open ground at its breach's outside point (not a tower's cells); 0 any
# The defending post under musket fire (docs/AI.md 41, 2026-10-27).
const S_DEF_FIRE := 290        # 1: a West street defender shot by shooters standing in the field answers from a building, charges them or falls back out of their reach (SiegeAI._df_fire); 0 it holds its post
const S_DEF_ZONE := 291        # 1: West street posts at the start stand out of the attackers' guns' reach from their deployment zone, and the defenders are placed at their posts in the deployment (0: as placed)
# Native siege (docs/AI.md 45, 2026-10-29).
const R_TORCH_GATE := 292      # 1: a melee batter unit (the torch raiders) attacking a town batters the attacked gate (Use now) while the storm has no ram to work it; 0 its fire pots only (the grenadiers' rule)
# The harbour (docs/AI.md 50, 2026-10-31).
const R_HARBOUR := 293         # 1: attacking amphibious units go in by water through the sea gate onto the quay and storm from inside (unbarring a gate); a defender holds the quay against them afloat; defending amphibious units sortie once by water onto the attackers' flank while the walls hold; 0 none of it (Easy)
# Archers walk in to lob over the wall (docs/AI.md 56, 2026-11-02).
const S_LOB_PCT := 294         # covering archers (lobbers) in the approach, the walls before their post holding no one in their range: they stand this % of their lobbed range (range_vs) from the nearest enemy on the ground behind the wall (SiegeAI._lob_stand); 0 they keep the post
# Poles and a ram storm the fort (docs/AI.md 60, 2026-11-05): the West harbour fort (SiegeAI._fort_need, fort_press).
const S_FORT_POLES_PCT := 295  # attackers with ladders or scaling poles (and no better way in) storm the fort at this % of the defenders' men x cost (FORT_STORM_ODDS 250 as built)
const S_FORT_RAM_PCT := 296    # ... with a ram (or a batterer / fire, S_FORT_BATTER) at this %
const S_FORT_GUN_PCT := 297    # ... with guns of their own at this %
const S_FORT_PRESS := 298      # 1: the storm of the fort goes on when the town round it falls (the battle ends when the fort falls, the storm gives up or time runs out), and a side that chose the town weighs the storm again against the fort's garrison; 0 the town taken ends the battle with the fort holding
const S_FORT_BATTER := 299     # 1: a gate batterer (the torch raiders), or fire missiles against a walls-1 fort's timber gate, count as a ram for S_FORT_RAM_PCT; 0 only a ram
# The play library (docs/AI.md 44, 2026-10-27): scripted historical plays
# (sim/plays.gd) a side runs by its scenario's ai_plays bits. Ids 300-309
# the framework and the tercio, 310-319 the countermarch, 320-329 the ambush,
# 330-339 the Swedish salvo; 304-310, 312-319, 326-329 unused
# (KNOB_GAPS: 0, no row).
const PLAYS_ON := 300          # 1: the side runs the plays its ai_plays bits allow (Plays.army_think); 0 none (Easy)
const TERCIO := 301            # 1: the tercio (docs/AI.md 44.1): pike blocks with musket sleeves at their corners, the sleeves behind the block under horse; 0 never
const TERCIO_FILES := 302      # ... a block stands max(this, isqrt(men)) files wide
const TERCIO_HORSE_R := 303    # ... riders this near a sleeve moving toward it (or with an attack order on it, twice this) send it behind the block
const CM_AUTO := 311           # 1: the side's West gun foot lines fire by ranks on Auto (the countermarch, UT.AB_ROLL; BattleSim _cm_rolls; ai_plays bit 1); 0 volleys
# The native ambush (docs/AI.md 44.5, 2026-10-29; ai_plays bit 2): ids 320-329.
const AMBUSH := 320            # 1: the ambush from cover with a feigned retreat (Plays: hidden foot in the woods, a bait that falls back, the spring); 0 never
const AMBUSH_BAIT := 321       # ... units standing out as the bait
const AMBUSH_PULL_R := 322     # ... an enemy unit this near the bait (centroids) sends it back to the hidden line at the walk
const AMBUSH_SPRING_R := 323   # ... an enemy unit this near a hidden unit (box to box) springs the ambush
const AMBUSH_FIGHT_T := 324    # ... a sprung unit that has fought this long and is not winning melts back into the woods
const AMBUSH_FLANK := 325      # 1: half the hidden units take a second wood on the enemy's flank when there is one (Skilled); 0 one wood
# The Swedish salvo (docs/AI.md 44.6, 2026-10-29; ai_plays bit 3): ids 330-339.
const SALVO := 330             # 1: the Swedish salvo (Plays: two musket lines hold their fire, close, fire as one, the pike and horse charge behind it); 0 never
const SALVO_RANGE_R := 331     # ... it starts on an enemy foot unit this near (box to box) one of the side's musket lines, not charging it
const SALVO_FIRE_R := 332      # ... the lines walk to this distance (box to box) of the target and fire
const SALVO_WAIT_T := 333      # ... a line still reloading at the range waits this long for the fuller volley, then fires what is loaded
const SALVO_MUSKET_CHARGE := 334  # 1: the lines charge with the butt behind their volley (Skilled); 0 they reload and fire at will
const SALVO_RESET_T := 335     # ... the charge lasts this long (or until the target routs); then the lines go back to the countermarch and a new target may be taken
# The salvo's redesign (docs/AI.md 44.6 "Redesign", 2026-10-30).
const SALVO_TARGET := 336      # ... its targets: 0 any foot (as built); 1 no pike block and no braced unit; 2 shooters only (gun foot); 1 and 2 prefer a musket line or a shaken / disordered unit
const SALVO_BACK_R := 337      # ... the tick after the volley the lines step back at the walk to this distance (box to box) of the target, then fire on Auto; 0 they stand (as built)
const SALVO_PIKE_CHARGE := 338  # 1: the melee foot charge the volleyed unit with the horse (as built; Skilled); 0 only the horse, the foot stay behind the lines as their screen
const SALVO_RUN_R := 339       # ... the lines close the last this many metres (box to box) at the run; 0 at the walk
# A fleet at the shore (docs/AI.md 62, 2026-11-05): ids 340-343.
const SH_LAND_DEF := 340       # 1: a defending ship sends her landing party ashore once the town is stormed (an attacker in its streets or on its walls) or her guns have had nothing to shoot at for SH_IDLE_T; 0 never (Easy)
const SH_IDLE_T := 341         # ... ticks
const SH_LAND_ATT_PCT := 342   # an attacking ship sends her party ashore once her side storms (the assault; the field: the engagement) while its strength is under this % of the enemy's; 0 never (Easy)
const SH_FOCUS := 343          # 1: a ship's guns take enemy ships first, then batteries, in reach (else fire at will); 0 fire at will
# Paths clear of the enemy (docs/AI.md 64, 2026-11-06): ids 344-345.
const RT_DETOUR_PCT := 344     # a unit on a move goes round the enemy's boxes and fronts by a way at most this % longer than the plain one (twice that round a box in the way); 0 the plain way (Easy)
const RT_TOWN_PCT := 345       # ... the same in a settlement battle (the siege AI); 0 the plain way (every skill: going round moved the storms' balance)
# Buildings block a flat shot; cover facing the enemy (docs/AI.md 65, 2026-11-06): ids 350-351.
const LOF_PICK := 350          # 1: a flat-weapon missile unit's target choice (_mis_close, focus fire) on a map with houses or walls takes the nearest target it has a line of fire to, a target behind a house only when it has none (the sim's attack order then walks round for a line); 0 the nearest (Easy)
const COVER_DIR := 351         # 1: cover troops' spots (_cover_spot) want cover between them and the enemy (BattleSim.cover_rating against the front); 0 any cover round the man (Easy)
# The siege AI reads lines and cover (docs/AI.md 66, 2026-11-06): ids 360-362 (352-359 left for a parallel pass).
const S_LOF_PICK := 360        # 1: a storming flat-weapon missile unit (SiegeAI._storm) counts a defender it has no line of fire to S_LOF_PUSH farther (those it can hit first); 0 the nearest (Easy)
const S_COVER_DIR := 361       # 1: a West skirmisher's strongpoint (SiegeAI._sp_cover) scores the cover facing the street mouth (BattleSim.cover_rating_front for its troop type) as well as the cover cells round it; 0 the cells only (Easy)
const S_LOF_STEP := 362        # a defending flat-weapon missile unit at its post with attackers in reach and no line of fire at any steps to the best fire spot this near (metres, sim units; BattleSim.fire_spot); 0 it stands (Easy)
const S_LOF_LEASH := 363       # S_LOF_STEP's step for a line goes at most this far from the post (metres, sim units; looked for this far round where it stands); 0: S_LOF_STEP (docs/AI.md 67)
const S_LOF_HOME := 364        # 1: a defender stepped off its post walks back to it once it has no line there and no spot within the leash, or no attacker is left in its reach; 0 it stays where it stepped (Easy)
# Suppression (docs/AI.md 69, 2026-11-06): ids 365-368.
const SUPPRESS := 365          # 1: suppression on (BattleSim's meter and states; on in a battle when both sides' profiles have it); 0 none at all (Easy: the tutorial and Easy play as before)
const SUPP_FALLBACK := 366     # 1: a pinned AI unit not in a melee walks to the nearest cover against its shooter within BattleSim.SUPP_FALL_R (supp_cover_spot) and stands there while suppressed; 0 it stays (Easy)
const SUPP_FLANK_PCT := 367    # chance (%) at each think that a free melee unit whose target is pinned in front of it goes round to its flank first (BattleAI._flank; the siege AI's storm counts a pinned defender SUPP_PULL nearer instead); 0 never (Easy)
const SUPP_HOLD := 368         # 1: a missile unit whose target is suppressed or pinned keeps it (no change to a nearer one: fire superiority holds the pin); 0 as before (Easy)
# The fort overwatches the plaza (docs/AI.md 70, 2026-11-06).
const S_FORT_FALLBACK := 369   # 1: when a West fort town's streets fall (SiegeAI._fort_streets_lost: the plaza's capture running or half the street line gone) the defenders' shooters fall back onto the fort's walls nearest the plaza and fire over it, S_FB_GATE melee units hold its gate from inside; 0 they fight on in the streets
const S_FB_GATE := 370         # ... this many melee units (nearest the gate) hold the fort's gate
# Suppression, second pass (docs/AI.md 71, 2026-11-06): id 371.
const SUPP_FLANK_TIME := 371   # 1: BattleAI's flank of a pinned unit (SUPP_FLANK_PCT) only when the melee unit can run the way round (1.5 x the gap) before the pin lapses with no further fire (BattleSim.supp_pin_left); else it goes straight in on the pinned front; 0 as the first pass (Easy)
# Shots strike the walls they cross (docs/AI.md 73, 2026-11-06): id 373 (374 unused: KNOB_GAPS).
const ART_ARC_PCT := 373       # a stone battery's target scan (BattleAI's artillery scan, BattleSim._art_think's fire at will): a target its stone's arc cannot reach (BattleSim.art_arc_strike: it would strike a wall, tower or shut gate first) scores this % (100: as any other, Easy: it shoots at the men and hits the wall)
# The fort towns tuned (docs/AI.md 72, 2026-11-06): ids 372, 375-376.
const S_FORT_ANSWER := 372     # 1: the attackers of a West fort town answer the fort's walk: their storming shooters and guns take a fort wall unit in their reach and line as a target (FORT_ANSWER_PUSH farther than a street defender), so the walk over the plaza is shot at and suppressed; 0 they leave the fort be (the town is the prize), as before
const S_FB_LINE_PCT := 375     # S_FORT_FALLBACK's trigger: the shooters fall back when the plaza's capture runs or this % of the street line is routing or gone (the sally's 50 % before)
const S_FORT_LINE_PCT := 376   # a West fort town (walls 1-2): the defenders' line units hold the street this % of the way from its mouth to the plaza (SiegeAI._strongpoint); 0: SP_PAL_LINE_PCT (80, defence in depth)
# Targeting the works, towers that fall (docs/AI.md 75, 2026-11-07): ids 377-378.
const S_TOWER_HIT := 377       # 1: a besieging battery in the storm, with a breach made near the assault point, shoots the standing tower beside that breach whose engine or wall men still cover it (SiegeAI._tower_cover) until it falls; 0: fire at will there as before
const S_BATTER_POOL := 378     # > 0: the batter rule's "enough shot to breach it" (SiegeAI._batter_for) counts the shot of every battering battery of the side (they focus on one stretch) and this % of it hitting (an aimed stone hits a stretch 70-85 % of the time at 120 m, the volley probe); 0: this battery's alone at BATTER_HIT_PCT 40 %, as before (with the walls' share per blow of 2026-11-07 one battery never passes it at walls 2-3)
# The missile screen marches on an attack-move (docs/AI.md 95, 2026-11-27): id 379.
const ADV_SCREEN := 379        # 1: in the field advance BattleAI._issue_line marches the line's missile screen (CLS_MISSILE, not a line gun, shot left, its slot not a cover spot, no part in a play) to its slot on an attack-move (ORDER_ADVANCE: it halts and shoots what comes in reach, the sim counts its skirmish fall-backs as a human's); 0 plain moves, as before (scenario "ai_adv" overrides per side: BattleAI.adv_on)
const S_ADV_HOLD := 380        # ticks: in a town storm SiegeAI._storm marches a storming shooter (CLS_MISSILE, shot left, fire at will on, an open town with no works) to its street mouth and into the plaza on an attack-move (ORDER_ADVANCE: it halts and shoots what comes in reach) until it has stood halted on it this many ticks in the battle (BattleSim.u_shold), then on plain moves; 0 plain moves, as before (scenario "ai_shold" overrides per side: BattleAI.storm_hold)
const N_KNOBS := 381
## Knob ids with no row (reserved ranges between the competencies' blocks):
## [first, last + 1); they read 0.
const KNOB_GAPS: Array = [[304, 311], [312, 320], [326, 330], [344, 350], [352, 360], [374, 375]]

# Deliberate mistakes (docs/AI.md 3, "Deliberate mistakes"), rolled with the
# sim's RNG at the decision point (battle_ai.gd _mistake): each is an order a
# player could give. Per side, a mistake made cannot recur for MK_COOLDOWN
# (BattleSim.ai_mist, hashed when a profile is not the default).
const M_LATE_FLANK := 0        # spears / cavalry ignore an enemy cavalry threat, a town reserve attackers near it, this think
const M_WRONG_TARGET := 1      # cavalry rides at the nearest enemy foot instead of the target it chose
const M_IDLE := 2              # a line unit is left idle when the lines engage
const M_CHASE := 3             # foot chase a routing enemy instead of the fight
const M_SPEAR_CHARGE := 4      # cavalry charges a braced front, or foot walk into a formed pike front
const M_MIS_FORGET := 5        # archers are not pulled back behind the line when the lines meet
const M_COMMIT_EARLY := 6      # the cavalry (the reserve) charges the enemy line before the lines meet (once a battle)
const M_GATE_OPEN := 7         # a defender's gate is not closed this time with attackers near
const M_EARLY_WD := 8          # the army withdraws while still in the fight (once a battle)
const N_MISTAKES := 9
const MISTAKE_NAMES: Array[String] = ["late_flank", "wrong_target", "idle", "chase", "spear_charge",
	"mis_forget", "commit_early", "gate_open", "early_wd"]

## [knob, EASY, AVERAGE, SKILLED], grouped by competency (docs/AI.md 3.x).
## AVERAGE = the old constant; SKILLED = AVERAGE (step 3 changes it).
const KNOBS: Array = [
	# Reaction (2: think interval).
	[ARMY_THINK, 35, 10, 10],
	[UNIT_THINK, 30, 10, 10],
	[REPLAN_DIST, 25 * M, 15 * M, 15 * M],
	[REPLAN_FACE, 48, 24, 24],
	# Deployment (3.1).
	[LINE_GAP, 4 * M, 4 * M, 4 * M],
	[LINE2_BACK, 35 * M, 35 * M, 35 * M],
	[MISSILE_AHEAD, 15 * M, 15 * M, 15 * M],
	[MAX_LINE, 12, 8, 8],
	[WING_GAP, 10 * M, 10 * M, 10 * M],
	# Approach and skirmish (3.2).
	[SKIRMISH_HALT, 105 * M, 105 * M, 105 * M],
	[ENGAGE_DIST, 60 * M, 60 * M, 60 * M],
	[ENGAGE_RUSH, 20 * M, 20 * M, 20 * M],
	[HALT_SHORT, 10 * M, 10 * M, 10 * M],
	[SKIRMISH_TICKS, 400, 1100, 1100],
	[SKIRMISH_MISSILE_PCT, 70, 70, 70],
	[SKIRMISH_AMMO_PCT, 5, 25, 25],
	[SHELLED_TICKS, 60, 60, 60],
	# Engagement and target choice (3.3).
	[CHARGE_RANGE, 35 * M, 35 * M, 35 * M],
	[SPEAR_CAV_R, 20 * M, 40 * M, 40 * M],
	# Flanking and the rear (3.4).
	[PIKE_ALT_PCT, 110, 150, 150],
	[FLANK_OUT, 14 * M, 14 * M, 14 * M],
	[FLANK_ARRIVE, 8 * M, 8 * M, 8 * M],
	[FLANK_TIMEOUT, 300, 300, 300],
	# Cavalry (3.5).
	[CAV_MELEE_TICKS, 50, 50, 50],
	[CAV_PULL_DIST, 45 * M, 45 * M, 45 * M],
	[CAV_PULL_BIAS, 40 * M, 40 * M, 40 * M],
	[CAV_PULL_TICKS, 100, 100, 100],
	[CAV_STAGE_TICKS, 250, 250, 250],
	[CAV_RESTAGE_DIST, 20 * M, 20 * M, 20 * M],
	[CAV_STAGE_OUT, 25 * M, 25 * M, 25 * M],
	[CAV_STAGE_BACK, 20 * M, 20 * M, 20 * M],
	[CAV_ARROW_REACT, 30, 30, 30],
	[CAV_SHELL_REACT, 30, 30, 30],
	[UNPROTECTED, 30 * M, 30 * M, 30 * M],
	[CAV_THREAT, 25 * M, 60 * M, 60 * M],
	[CAV_SC_ROUTER, 5000, 1000, 1000],
	[CAV_SC_MISSILE, 4000, 4000, 4000],
	[CAV_SC_MISSILE_FIRE, 2600, 2600, 2600],
	[CAV_MISSILE_CLOSE, 50, 50, 50],
	[CAV_SC_BATTERY, 4200, 4200, 4200],
	[CAV_SC_BATTERY_GUARDED, 2200, 2200, 2200],
	[CAV_SC_CAV_THREAT, 3500, 3500, 3500],
	[CAV_SC_ENGAGED, 3000, 3000, 3000],
	[CAV_SC_ENGAGED_BRACED, 3000, 2500, 2500],
	[CAV_SC_MISSILE_LATE, 2000, 2000, 2000],
	[CAV_SC_DIST, 4, 4, 4],
	[CAV_SC_UPHILL, 0, 6000, 6000],
	[CAV_SC_WOODS_PATH, 0, 30, 30],
	[CAV_SC_WOODS_AT, 0, 600, 600],
	# Missile use (3.6).
	[MIS_BEHIND, 25 * M, 25 * M, 25 * M],
	[MIS_FALLBACK, 40 * M, 40 * M, 40 * M],
	[SHELTER_CAV_R, 0, 70 * M, 70 * M],
	# Artillery (3.7).
	[ART_BACK, 25 * M, 25 * M, 25 * M],
	[ART_MOVE, 30 * M, 30 * M, 30 * M],
	[ART_DEPLOY_MOVE, 1000 * M, 25 * M, 25 * M],
	[GUARD_OUT, 14 * M, 14 * M, 14 * M],
	[GUARD_FWD, 5 * M, 5 * M, 5 * M],
	[GUARD_RANGE, 70 * M, 70 * M, 70 * M],
	[GUARD_MIN_MELEE, 5, 5, 5],
	[REFILL_SAFE, 35 * M, 35 * M, 35 * M],
	[REFILL_WATCH, 100 * M, 100 * M, 100 * M],
	[REFILL_LOW_PCT, 25, 25, 25],
	[REFILL_FULL_PCT, 75, 75, 75],
	[ART_SC_BATTERY, 900, 900, 900],
	[ART_SC_PIKE_PCT, 150, 150, 150],
	[ART_SC_CAV_PCT, 50, 50, 50],
	[ART_SC_STILL_NUM, 4, 4, 4],
	[ART_SC_STILL_DEN, 3, 3, 3],
	[ART_SC_MOVING_PCT, 50, 50, 50],
	[SIDESTEP, 40 * M, 40 * M, 40 * M],
	# Reserves and rotation (3.8).
	[RETIRE_ALIVE_PCT, 0, 30, 30],
	[RETIRE_TICKS, 300, 300, 300],
	[RETIRE_BACK, 60 * M, 60 * M, 60 * M],
	# Morale and chain routs (3.9).
	[RETIRE_MORALE, 350, 350, 350],
	# Terrain and woods (3.10).
	[HOLD_DH, 1000 * M, 4 * M, M / 2],
	[HOLD_TICKS, 2400, 2400, 2400],
	[HOLD_REACT, 25 * M, 25 * M, 25 * M],
	[HOLD_OUTSHOT_PCT, 130, 130, 130],
	[HOLD_OUTSHOT_SLACK, 200, 200, 200],
	[HOLD_FIGHT_DIV, 3, 3, 3],
	[DETOUR_GRADE, 1 << 20, 614, 614],
	[DETOUR_MIN, 35 * M, 35 * M, 35 * M],
	[DETOUR_LONG, 17, 17, 17],
	[DETOUR_OUT, 25 * M, 25 * M, 25 * M],
	[DETOUR_GENTLE_NUM, 2, 2, 2],
	[DETOUR_GENTLE_DEN, 3, 3, 3],
	[DETOUR_TIMEOUT, 400, 400, 400],
	[CREST_GAIN, 1000 * M, 1536, 1536],
	[CREST_REACH, 40 * M, 40 * M, 40 * M],
	[DEPLOY_SHIFT, 0, 30 * M, 30 * M],
	[DEPLOY_GAIN, 2 * M, 2 * M, 2 * M],
	[DEPLOY_MARGIN, 50 * M, 50 * M, 50 * M],
	[RISE_LAT, 12 * M, 12 * M, 12 * M],
	[RISE_FWD, 10 * M, 10 * M, 10 * M],
	[RISE_GAIN, 1000 * M, 1024, 1024],
	[RISE_LOF_BONUS, 0, 4 * M, 4 * M],
	[LINE_SPAN, 30 * M, 30 * M, 30 * M],
	# Knowing when to quit (3.14).
	[WD_MIN_TICK, 600, 600, 600],
	[WD_FOE_PCT, 15, 30, 30],
	[WD_START_PCT, 10, 20, 20],
	# Pursuit and discipline (3.13).
	[MIS_ROUTER_R, 40 * M, 40 * M, 40 * M],
	[S_FOOT_ROUTER_R, 200 * M, 80 * M, 80 * M],
	[S_MIS_ROUTER_R, 40 * M, 40 * M, 40 * M],
	[S_CAV_ROUTER_R, 200 * M, 200 * M, 200 * M],
	# Sieges, attacking (3.11).
	[S_BEATEN_PCT, 20, 35, 35],
	[S_STAGE_OUT, 160 * M, 160 * M, 160 * M],
	[S_ART_OUT, 165 * M, 165 * M, 165 * M],
	[S_COVER_OUT, 110 * M, 110 * M, 110 * M],
	[S_HACK_AFTER, 0, 1200, 1200],
	[S_HACKERS, 4, 2, 2],
	[S_LADDER_UNITS, 1, 2, 3],
	[S_LADDER_DEF_W, 0, 1, 3],
	[S_LADDER_AFTER, 0, 300, 300],
	[S_TOWER_FOCUS, 0, 1, 1],
	[S_COUNTER_BAT, 40 * M, 60 * M, 90 * M],
	[S_ESC_REPLY, 0, 1, 1],
	[S_RAM_WAIT, 0, 0, 900],
	[S_LADDER_WALLS, 1, 2, 2],
	[S_LADDER_FOLLOW, 0, 1, 1],
	[S_CIT_WAIT, 50 * M, 50 * M, 50 * M],
	[S_STORM_R, 45 * M, 45 * M, 45 * M],
	[S_SPREAD, 25 * M, 25 * M, 25 * M],
	[S_STALL_TICKS, 1500, 1500, 1500],
	[S_STALL_PROG, 10, 10, 10],
	[S_ASSAULT_ALL, 600, 2400, 2400],
	[S_ALLOUT_PCT, 120, 120, 120],
	[S_KEEP_PCT, 150, 150, 150],
	[S_GATE_HP_W, 0, 4, 4],
	[S_ART_SPREAD, 30 * M, 30 * M, 30 * M],
	[S_ART_REACH_PCT, 92, 92, 92],
	[S_ART_CLOSE_PCT, 70, 70, 70],
	[S_HACK_RUN, 40 * M, 40 * M, 40 * M],
	[S_OUTSIDE_R, 40 * M, 40 * M, 40 * M],
	[S_FOOT_SPREAD, 34 * M, 34 * M, 34 * M],
	[S_PLAZA_HUNT, 15 * M, 15 * M, 15 * M],
	[S_STORM_RUN, 25 * M, 25 * M, 25 * M],
	[S_CIT_HACKERS, 3, 3, 3],
	[S_CIT_GATHER, 20 * M, 20 * M, 20 * M],
	[S_CIT_SPREAD, 14 * M, 14 * M, 14 * M],
	[S_PLAZA_RUN, 40 * M, 40 * M, 40 * M],
	[S_MIS_SPREAD, 26 * M, 26 * M, 26 * M],
	[S_MIS_BREACH, 40 * M, 40 * M, 40 * M],
	[S_OPEN_PCT, 112, 112, 112],
	[S_OPEN_OUT, 50 * M, 50 * M, 50 * M],
	[S_CAV_OUTSIDE_R, 100 * M, 100 * M, 100 * M],
	[S_CAV_WING, 90, 90, 90],
	[S_CAV_WING_STEP, 30, 30, 30],
	[S_CAV_BACK, 20 * M, 20 * M, 20 * M],
	# Sieges, defending (3.12).
	[S_GATE_POST_R, 20 * M, 20 * M, 20 * M],
	[S_GATE_REACT, 25 * M, 25 * M, 25 * M],
	[S_STREET_R, 60 * M, 60 * M, 60 * M],
	[S_RESERVE_R, 60 * M, 140 * M, 140 * M],
	[S_RESERVE_RUN, 30 * M, 30 * M, 30 * M],
	[S_CLOSE_R, 40 * M, 100 * M, 100 * M],
	[S_OFFWALL_R, 15 * M, 40 * M, 40 * M],
	[S_CIT_LOST_R, 10 * M, 30 * M, 30 * M],
	[S_CIT_SHUT_R, 25 * M, 25 * M, 25 * M],
	[S_CIT_REACT, 8 * M, 8 * M, 8 * M],
	[S_CIT_OUTNUMBER_PCT, 200, 100, 100],
	# The layout at the attacked gate (part 2c).
	[S_MOUTH, 0, 1, 1],
	[S_MOUTH_IN, 2 * M, 2 * M, 2 * M],
	[S_MOUTH_REACT, 24 * M, 24 * M, 24 * M],
	[S_GUARD_JOIN, 0, 120 * M, 120 * M],
	[S_READ_R, 0, 220 * M, 260 * M],
	[S_READ_PCT, 0, 50, 35],
	[S_READ_TICKS, 0, 100, 30],
	[S_MOUTH_W, 20 * M, 20 * M, 20 * M],
	[S_PLAZA_REACT, 20 * M, 20 * M, 20 * M],
	[S_ROT_PCT, 0, 40, 60],
	[S_SHUT_EMPTY, 0, 1, 1],
	[S_TOKEN_MEN, 60, 60, 60],
	[S_MOUTH_FRONTS, 1, 1, 1],
	[S_MOUTH_BACK, 0, 0, 20 * M],
	[S_ROT_LULL, 0, 0, 1],
	[AK_USE, 0, 1, 1],
	[AK_FIRE_WOOD, 0, 1, 1],
	[AK_WAVER_PCT, 0, 35, 50],
	[AK_ARMOUR, 999, 12, 9],
	[AK_BLAST_MEN, 9999, 80, 60],
	[AK_FIRE_GATE, 0, 1, 1],
	[WG_BACK, 40 * M, 40 * M, 50 * M],
	[WG_THREAT, 0, 40 * M, 60 * M],
	[WG_FLEE, 25 * M, 25 * M, 35 * M],
	[WG_EMPTY_PCT, 0, 15, 30],
	[WG_RANGE, 150 * M, 150 * M, 150 * M],
	[FORAGE_AI, 0, 1, 1],
	[CAMEL_HORSE, 0, 4500, 5000],
	[EL_LINE, 0, 4300, 4300],
	[EL_PIKE, 0, 0, 1500],
	[EL_NO_STAGE, 0, 1, 1],
	[EL_KILL_R, 0, 30 * M, 60 * M],
	[EL_GATE, 0, 1, 1],
	[EL_STORM, 1, 0, 0],
	[GEN_THINK, 0, 1, 1],
	[GEN_BACK, 30 * M, 30 * M, 25 * M],
	[GEN_RALLY_MOR, 0, 300, 400],
	[GEN_RALLY_R, 0, 120 * M, 160 * M],
	[GEN_CHARGE_MOR, 0, 200, 260],
	[GEN_CHARGE_R, 0, 100 * M, 140 * M],
	[GEN_MELEE, 150, 150, 100],
	[DOG_R, 60 * M, 60 * M, 75 * M],
	[DOG_ANY, 1, 0, 0],
	[S_TOWER_FOLLOW, 1, 2, 3],
	[S_TOWER_CREW, 0, 1, 1],
	[FW_PLACE, 0, 1, 2],
	[FW_AHEAD, 10 * M, 10 * M, 10 * M],
	[FW_CAMP, 0, 1, 1],
	[CAMP_HOLD, 0, 6000, 6000],
	[S_LART_PCT, 0, 85, 85],
	[S_LART_WALL_R, 0, 80 * M, 120 * M],
	[CH_ATTEMPT, 0, 0, 1],
	[CH_ATTEMPT_R, 60 * M, 60 * M, 60 * M],
	[CH_PARLEY_R, 0, 80 * M, 80 * M],
	[CH_BACK, 15 * M, 15 * M, 15 * M],
	[CH_SAB_R, 0, 0, 120 * M],
	[CH_SAB_GUARD, 20 * M, 20 * M, 20 * M],
	# Destruction AI (docs/AI.md 35).
	[S_BATTER, 0, 1, 1],
	[S_BATTER_DMG, 150, 150, 150],
	[S_BATTER_PCT, 0, 100, 100],
	[S_BATTER_T, 0, 4800, 4800],
	[S_BREACH_UNITS, 2, 3, 4],
	[S_WALL_LEAVE_PCT, 0, 33, 33],
	[S_RUIN_LEAVE_PCT, 0, 33, 33],
	[S_PLUG, 0, 4, 4],
	# Roles step 2 (docs/AI.md 36).
	[R_CARACOLE, 0, 1, 1],
	[R_SK_DRIFT, 0, 1, 1],
	# Battle AI loose ends after batch 3 (docs/AI.md 39).
	[CH_PARLEY_BONUS, 0, 1, 1],
	[R_GREN_SIEGE, 0, 1, 1],
	[R_BATTER_BLD, 0, 40 * M, 40 * M],
	[S_PLUG_DEEP, 0, 12 * M, 12 * M],
	[S_BATTER_OPEN, 0, 1, 1],
	# The defending post under musket fire (docs/AI.md 41): Easy keeps its men where they stand (a deliberate mistake).
	[S_DEF_FIRE, 0, 1, 1],
	[S_DEF_ZONE, 0, 1, 1],
	# Native siege (docs/AI.md 45).
	[R_TORCH_GATE, 0, 1, 1],  # (Easy: no ability order, as the grenadiers' R_GREN_SIEGE)
	# The harbour (docs/AI.md 50): Easy fights its canoes on land and ignores them afloat (a deliberate mistake).
	[R_HARBOUR, 0, 1, 1],
	# Archers walk in to lob over the wall (docs/AI.md 56): Easy keeps its archers at the post (a deliberate mistake).
	[S_LOB_PCT, 0, 85, 85],
	# Poles and a ram storm the fort (docs/AI.md 60): Easy keeps the slice 2c rule (250 % whatever the kit, the town ends it).
	[S_FORT_POLES_PCT, 250, 180, 180],
	[S_FORT_RAM_PCT, 250, 150, 150],
	[S_FORT_GUN_PCT, 250, 120, 120],
	[S_FORT_PRESS, 0, 1, 1],
	[S_FORT_BATTER, 0, 1, 1],
	# The fort overwatches the plaza (docs/AI.md 70): Easy fights on in the streets (a deliberate mistake).
	[S_FORT_FALLBACK, 0, 1, 1],
	[S_FB_GATE, 0, 2, 2],
	[PLAYS_ON, 0, 1, 1],
	[TERCIO, 0, 1, 1],
	[TERCIO_FILES, 8, 14, 14],
	[TERCIO_HORSE_R, 80 * M, 80 * M, 80 * M],
	# The countermarch (docs/AI.md 44.2): Easy volleys as before (a deliberate mistake).
	[CM_AUTO, 0, 1, 1],
	# The native ambush (docs/AI.md 44.5): Easy never lies in wait (a deliberate mistake).
	[AMBUSH, 0, 1, 1],
	[AMBUSH_BAIT, 1, 1, 1],
	[AMBUSH_PULL_R, 120 * M, 120 * M, 120 * M],
	[AMBUSH_SPRING_R, 40 * M, 40 * M, 40 * M],
	[AMBUSH_FIGHT_T, 200, 200, 200],
	[AMBUSH_FLANK, 0, 0, 1],
	# The Swedish salvo (docs/AI.md 44.6): Easy never holds its fire for it (a deliberate mistake).
	# A fleet at the shore (docs/AI.md 62): Easy keeps its crews aboard and fires at will (a deliberate mistake).
	[SH_LAND_DEF, 0, 1, 1],
	[SH_IDLE_T, 600, 600, 450],
	[SH_LAND_ATT_PCT, 0, 300, 400],
	[SH_FOCUS, 0, 1, 1],
	# Paths clear of the enemy (docs/AI.md 64): Easy walks the plain way across the enemy's front (a deliberate mistake).
	[RT_DETOUR_PCT, 0, 50, 50],
	[RT_TOWN_PCT, 0, 0, 0],
	# Buildings block a flat shot (docs/AI.md 65): Easy shoots at the nearest and takes any cover (a deliberate mistake).
	[LOF_PICK, 0, 1, 1],
	[COVER_DIR, 0, 1, 1],
	# The siege AI reads lines and cover (docs/AI.md 66): Easy as before (a deliberate mistake).
	[S_LOF_PICK, 0, 1, 1],
	[S_COVER_DIR, 0, 1, 1],
	[S_LOF_STEP, 0, 12 * M, 12 * M],
	# The third pass (docs/AI.md 67): the step reaches 20 m for a line and comes back when the line is lost.
	[S_LOF_LEASH, 0, 20 * M, 20 * M],
	[S_LOF_HOME, 0, 1, 1],
	# Suppression (docs/AI.md 69): Easy has none at all, and its AI does not use it.
	[SUPPRESS, 0, 1, 1],
	[SUPP_FALLBACK, 0, 1, 1],
	[SUPP_FLANK_PCT, 0, 50, 75],
	[SUPP_HOLD, 0, 1, 1],
	[SUPP_FLANK_TIME, 0, 1, 1],
	# Shots strike the walls they cross (docs/AI.md 73): Easy keeps shooting at the men behind the wall (a deliberate mistake).
	[ART_ARC_PCT, 100, 10, 10],
	[S_FORT_ANSWER, 0, 1, 1],
	[S_FB_LINE_PCT, 50, 75, 75],
	[S_FORT_LINE_PCT, 0, 40, 40],
	# Targeting the works, towers that fall (docs/AI.md 75): Easy as before.
	[S_TOWER_HIT, 0, 1, 1],
	[S_BATTER_POOL, 0, 40, 40],   # (2026-11-07: 70 had the one Rome battery spend its load on a walls-2 stretch, attacker wins 46 -> 18 %; at 40 one battery alone does not batter walls 2, three together do)
	[SALVO, 0, 1, 1],
	[SALVO_RANGE_R, 60 * M, 60 * M, 60 * M],
	[SALVO_FIRE_R, 25 * M, 25 * M, 25 * M],
	[SALVO_WAIT_T, 50, 50, 50],
	[SALVO_MUSKET_CHARGE, 0, 0, 1],
	[SALVO_RESET_T, 300, 300, 300],
	[SALVO_TARGET, 1, 1, 1],
	[SALVO_BACK_R, 45 * M, 45 * M, 45 * M],
	[SALVO_PIKE_CHARGE, 0, 0, 1],
	[SALVO_RUN_R, 0, 0, 0],
	# Behaviours a level switches off (Average: on, as before).
	[CLEAR_SPOT, 0, 1, 1],
	[MIS_SKIRM, 0, 1, 1],
	[MIS_CLEAN, 1, 1, 1],
	[CAV_STAGE_FRONT, 0, 1, 1],
	[FLANK_PCT, 30, 100, 100],
	[WD_EARLY_PCT, 75, 0, 0],
	[IDLE_TICKS, 600, 600, 600],
	# Deliberate mistakes: % per roll (Average and Skilled: never rolled).
	[MK_COOLDOWN, 30, 100, 100],
	[MK_BASE + M_LATE_FLANK, 50, 0, 0],
	[MK_BASE + M_WRONG_TARGET, 15, 0, 0],
	[MK_BASE + M_IDLE, 50, 0, 0],
	[MK_BASE + M_CHASE, 90, 0, 0],
	[MK_BASE + M_SPEAR_CHARGE, 35, 0, 0],
	[MK_BASE + M_MIS_FORGET, 60, 0, 0],
	[MK_BASE + M_COMMIT_EARLY, 15, 0, 0],
	[MK_BASE + M_GATE_OPEN, 50, 0, 0],
	[MK_BASE + M_EARLY_WD, 35, 0, 0],
	# Skilled behaviours (step 3; 0 = off).
	[SK_MEM, 0, 0, 1],
	[SK_ASSIGN, 0, 0, 1],
	[SK_ASSIGN_REACH, 0, 0, 120],
	[SK_ASSIGN_SLACK, 0, 0, 5 * M],
	[SK_SC_PAIR, 0, 0, 25],
	[SK_SC_MATCH, 0, 0, 20],
	[SK_SC_BAD, 0, 0, 40],
	[SK_SC_FLANK, 0, 0, 30],
	[SK_SC_MORALE, 0, 0, 5],
	[SK_BREAK_MORALE, 0, 0, 400],
	[SK_PULL_READ, 0, 0, 1],
	[SK_WIN_PCT, 0, 0, 150],
	[SK_CAV_RESERVE, 0, 0, 1],
	[SK_CAV_PAIR, 0, 0, 600],
	[SK_PAIR_WAIT, 0, 0, 80],
	[SK_FOCUS, 0, 0, 1],
	[SK_AMMO_KEEP_PCT, 0, 0, 0],
	[SK_GUARD_CAV_R, 0, 0, 150 * M],
	[SK_RESERVE, 0, 0, 1],
	[SK_RESERVE_BACK, 0, 0, 30 * M],
	[SK_ROTATE, 0, 0, 1],
	[SK_ROT_MORALE_PCT, 0, 0, 40],
	[SK_ROT_DELAY, 0, 0, 60],
	[SK_ROT_SAFE_R, 0, 0, 60 * M],
	[SK_WAVER_PULL, 0, 0, 300],
	[SK_MIS_EARLY_R, 0, 0, 70 * M],
	[SK_SPEAR_LEAD, 0, 0, 30],
	[SK_ART_PULL, 0, 0, 1],
	[SK_CAV_COUNTER, 0, 0, 1500],
	[SK_WD_COVER, 0, 0, 150],
	[SK_STORM_STAGGER, 0, 0, 0],
	[SK_FEINT, 0, 0, 1],
	[SK_WALL_ART, 0, 0, 0],
	[S_WALL_SHIFT, 0, 1, 1],
	[SK_MIS_DOWN_PCT, 0, 0, 25],
	[SK_BREACH, 0, 0, 1],
	[SK_SALLY_R, 0, 0, 60 * M],
	[SK_MIRROR, 0, 0, 1],
	[SK_ANCHOR, 0, 0, 40 * M],
	[SK_SC_UPHILL, 0, 0, 4],
	[SK_SC_STICK, 0, 0, 25],
	[SK_SC_COVER, 0, 0, 35],
	# The missile screen marches on an attack-move (docs/AI.md 95).
	[ADV_SCREEN, 0, 1, 1],   # (2026-11-27, the ai_screen plan, mirrored armies: the ON side won 43 % of 144 on Easy, 67 % of 288 on Average, 68 % of 144 on Skilled; Easy below 45 % stays off)
	# The storm's shooters march on an attack-move (docs/AI.md 96), in open towns with no works only.
	[S_ADV_HOLD, 0, 600, 600],   # (2026-11-27, the ai_storm plan, open towns with no works, allowance 0 -> 600: Average attackers' share 68.8 -> 78.1 % of 48, Skilled 68.8 -> 87.5 % of 16; Easy keeps the plain march)
]

## Personality offsets [knob, CAUTIOUS, BALANCED, AGGRESSIVE], added to the
## skill's value (docs/AI.md 5: risk appetite). BALANCED is always 0. Step
## 1: every offset is 0 (the rows mark the knobs personality will move:
## when to quit, cavalry risk, how long to stand and shoot).
const STYLE: Array = [
	[WD_FOE_PCT, 0, 0, 0],
	[WD_START_PCT, 0, 0, 0],
	[S_BEATEN_PCT, 0, 0, 0],
	[CAV_SC_ENGAGED_BRACED, 0, 0, 0],
	[SKIRMISH_TICKS, 0, 0, 0],
]

# --------------------------------------------- diagnostic counters ------
# BattleSim.stat_aic[side * N_COUNTERS + C_*] (docs/AI.md 6): what the AI
# (or the side, for C_FLANK_HIT / C_AMMO_AT_ROUT) did. Diagnostics only:
# never read by the sim or the AI, not in state_hash().
const C_FLANK_HIT := 0         # charge impacts on the flank or rear of a ready enemy (any side)
const C_PULL_OUT := 1          # cavalry pull-outs from a melee
const C_ROTATION := 2          # a relief unit took over a tired unit's fight (none yet)
const C_SAVED := 3             # units that fell back mauled and returned to the fight
const C_INF_CHASE := 4         # foot ordered at a routing enemy
const C_SPEAR_RESP := 5        # spears turning on enemy cavalry ...
const C_SPEAR_RESP_T := 6      # ... ticks since that cavalry came within SPEAR_CAV_R (sum)
const C_MISSILE_CAUGHT := 7    # missile unit-thinks spent in melee
const C_AMMO_AT_ROUT := 8      # missiles left in missile units when they routed (sum) ...
const C_MISSILE_ROUTS := 9     # ... over this many routs
const C_RESERVE_COMMIT := 10   # reserves committed (none yet)
const C_MISTAKE := 11          # C_MISTAKE + M_*: deliberate mistakes made
const C_CAV_STAY := C_MISTAKE + N_MISTAKES  # cavalry stayed in a melee it was winning (Skilled)
const C_DOUBLE := C_CAV_STAY + 1   # timed double charges (two riders on one target within a few seconds)
const C_FOCUS := C_CAV_STAY + 2    # missile focus-fire orders
const C_GUARD_FREE := C_CAV_STAY + 3  # battery guards sent into the fight (no cavalry threat)
const C_WAVER_PULL := C_CAV_STAY + 4  # own waverers pulled back from a routing neighbour
const C_SIEGE := C_CAV_STAY + 5    # siege moves: feints, wall shifts, missiles down, breach charges, sallies
const C_ART_PULL := C_CAV_STAY + 6  # battery crews pulled back from an enemy coming for them
const C_GEN_RALLY := C_CAV_STAY + 7  # the general rode to a wavering or routing unit of ours
const C_GEN_CHARGE := C_CAV_STAY + 8  # the general's decisive charges
const C_DOG_RELEASE := C_CAV_STAY + 9  # war dog packs released
const C_WORKS := C_CAV_STAY + 10  # field works placed
const C_CH_ATTEMPT := C_CAV_STAY + 11  # assassins' attempts ordered
const C_CH_PARLEY := C_CAV_STAY + 12   # diplomats' parleys ordered
const C_CH_SABOTAGE := C_CAV_STAY + 13  # assassins sent to sabotage a battery
const C_PLAY_TERCIO := C_CAV_STAY + 14  # the tercio formed (docs/AI.md 44.1; once a battle per side)
const C_CM := C_CAV_STAY + 15  # the countermarch: the side's lines fired by ranks (once a battle a side; docs/AI.md 44.2)
const C_PLAY_AMBUSH := C_CAV_STAY + 16  # the ambush laid (docs/AI.md 44.5; once a battle per side)
const C_AMB_SPRING := C_CAV_STAY + 17  # ... sprung (the whole hidden line at once, or one hidden unit after a melt)
const C_AMB_MELT := C_CAV_STAY + 18  # ... a sprung unit not winning melted back into the woods
const C_PLAY_SALVO := C_CAV_STAY + 19  # the Swedish salvo: a target taken (docs/AI.md 44.6; each salvo)
const C_SALVO_VOLLEY := C_CAV_STAY + 20  # ... a line's salvo fired (every loaded man at once)
const C_SALVO_CHARGE := C_CAV_STAY + 21  # ... the charge behind it ordered
const C_SUPP_FLANK := C_CAV_STAY + 22  # suppression (docs/AI.md 69): a melee unit sent round a pinned enemy's flank ...
const C_SUPP_FALL := C_CAV_STAY + 23  # ... a pinned unit sent to cover
const N_COUNTERS := C_CAV_STAY + 24
const COUNTER_NAMES: Array[String] = ["flank_hits", "pull_outs", "rotations", "saved", "inf_chase",
	"spear_resp", "spear_resp_ticks", "missile_caught", "ammo_at_rout", "missile_routs", "reserve_commits",
	"mk_late_flank", "mk_wrong_target", "mk_idle", "mk_chase", "mk_spear_charge", "mk_mis_forget",
	"mk_commit_early", "mk_gate_open", "mk_early_wd", "cav_stay", "double_charges", "focus_orders",
	"guard_free", "waver_pull", "siege_moves", "art_pull", "gen_rally", "gen_charge", "dog_release",
	"works_placed", "ch_attempt", "ch_parley", "ch_sabotage", "play_tercio", "countermarch",
	"play_ambush", "amb_spring", "amb_melt", "play_salvo", "salvo_volley", "salvo_charge", "supp_flank", "supp_fall"]

# Skilled memory layout (BattleSim.ai_mem): MU_K ints per unit, then SD_K
# per side at n_units * MU_K + side * SD_K.
const MU_ASSIGN := 0           # matchup target + 1 (0 none)
const MU_A0 := 1               # cavalry: own men at the start of this melee; rotation: relief unit + 1
const MU_T0 := 2               # cavalry: the enemy's men then; rotation: tick the relief engaged
const MU_X := 3                # role: 1 reserve, 2 rotated out, 3 reserve cavalry, 4 + b: released guard of battery b
const MU_K := 4
const SD_SALLY := 0            # settlement defenders: a sally is out through this gate + 1
const SD_COMMIT := 1           # the reserve cavalry has been released (1)
const SD_WD := 2               # withdrawal in good order began at this tick + 1
const SD_SALLY_T := 3          # ... the sally began at this tick
const SD_K := 4


static var _tab: Array = []


## True when either side's profile keeps Skilled memory (SK_MEM).
static func uses_mem(skill: PackedInt32Array, style: PackedInt32Array) -> bool:
	for s in 2:
		if row(skill[s], style[s])[SK_MEM] != 0:
			return true
	return false


## The knobs of sim side `side` (its scenario's ai_skill / ai_style).
static func of(sim, side: int) -> PackedInt32Array:
	if _tab.is_empty():
		_build()
	return _tab[sim.ai_skill[side] * 3 + sim.ai_style[side]]


## The knobs of a skill level and personality.
static func row(skill: int, style: int) -> PackedInt32Array:
	if _tab.is_empty():
		_build()
	return _tab[clampi(skill, EASY, SKILLED) * 3 + clampi(style, CAUTIOUS, AGGRESSIVE)]


static func _build() -> void:
	# (Packed arrays are values: each row is filled in a local, then stored.)
	var tab: Array = []
	for s in 3:
		var base := PackedInt32Array()
		base.resize(N_KNOBS)
		base.fill(-0x7FFFFFFF)
		for g in KNOB_GAPS:
			for k in range(int(g[0]), int(g[1])):
				base[k] = 0
		for r in KNOBS:
			base[int(r[0])] = int(r[1 + s])
		for g in KNOB_GAPS:
			for k in range(int(g[0]), int(g[1])):
				if base[k] == -0x7FFFFFFF:
					base[k] = 0
		for k in N_KNOBS:
			if base[k] == -0x7FFFFFFF:
				push_error("ai_profile: knob %d has no value" % k)
		for y in 3:
			var p := base.duplicate()
			for r in STYLE:
				p[int(r[0])] += int(r[1 + y])
			tab.append(p)
	_tab = tab
