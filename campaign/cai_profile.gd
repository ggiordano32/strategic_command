extends RefCounted
## Campaign AI profiles (docs/AI.md sections 2, 4, 5 and 7): every ratio,
## odds cutoff, turn count, budget share and priority weight the campaign
## AI (campaign/cai.gd) decides with, as integer knobs per skill level, plus
## offsets per personality. Same discipline as the rules: integers only, no
## Dictionary iteration in rules code (the tables are arrays, in order).
##
## A faction's knobs are KNOBS[skill] + STYLE[style] (of(st, f)), where
##   skill = factions[f]["ai_skill"] if present, else
##           settings["ai_campaign_skill"] if present, else AVERAGE;
##   style = factions[f]["ai_style"] if present, else BALANCED.
## The keys are only written when not the default (new_campaign), so a
## campaign at Average / Balanced is byte for byte the state it always was
## (same CState.state_hash; no CState.VERSION bump: older states read the
## defaults). settings["ai_battle_skill"] / factions[f]["ai_battle_skill"]
## give the battle AI's skill for that faction's armies (battle_skill()).
##
## Step 1 (October 2026): the AVERAGE column is the AI as it was (every
## value exactly the old constant), every personality offset is 0.
## Step 2 (October 2026): the EASY column: this turn only, cheapest
## buildings, piecemeal single-type recruiting, nearest targets at poor
## odds, no gathering, screens, relief, sieges or stances, random-ish wars
## and no peace, plus the deliberate mistakes (M_*, rolled only where the
## level's MK_BASE + M_* is above 0: Average never draws from the RNG for
## them, so its campaigns are unchanged).
## Step 4 (October 2026): the SKILLED column (docs/AI.md 12): Average's
## thresholds with a few changes (no sheltering inside the walls, battles
## at 50 % odds or better) plus the SK_* behaviours, 0 at Easy and Average
## (those levels never run them and never draw the RNG for them):
## support-aware hunting, rallying spare armies on the main army, staging
## out of the enemy's reach, falling back from danger, storming before a
## relief, intercepting reliefs, counter-composition, war timed to the
## enemy's absence from the border and one front at a time. No mistakes.
##
## Also here: diagnostic counters of what the AI did (docs/AI.md 6), kept
## in a static Dictionary outside the state (never hashed, never read by
## the rules or the AI): count() / counters() / reset_counters().

const EASY := 0
const AVERAGE := 1
const SKILLED := 2
const CAUTIOUS := 0
const BALANCED := 1
const AGGRESSIVE := 2
const SKILL_NAMES: Array[String] = ["Easy", "Average", "Skilled"]
const STYLE_NAMES: Array[String] = ["Cautious", "Balanced", "Aggressive"]

# ------------------------------------------------------------ knob ids ---
# Economy and build order (4.1).
const RESERVE_TURNS := 0        # keep this many turns of upkeep in the bank
const BUILD_BUDGET_PCT := 1     # % of the money above the reserve spent on buildings a turn
const BUILD_CAPITAL_W := 2      # build order: the capital counts this much more region value
const WALLS_THREAT_DIV := 3     # walls where the threat exceeds 1 / this of the defence
const CUT_DEBT_PCT := 4         # in debt: disband until upkeep is at most this % of income
# Army composition and recruitment (4.2).
const UPKEEP_SHARE := 5         # % of income spent on army upkeep at most ...
const WAR_SHARE := 6            # ... plus this at war ...
const CHEST_SHARE := 7          # ... plus this per turn of income in the bank ...
const CHEST_SHARE_MAX := 8      # ... up to this
const RECRUIT_BUILDING_W := 9   # recruiting centre score per military building level ...
const RECRUIT_THREAT_DIV := 10  # ... plus the threat divided by this ...
const RECRUIT_FRONTIER_W := 11  # ... plus this on the frontier
const RECRUIT_MAX := 12         # at most this many recruits a turn
const RECRUIT_RESERVE_DIV := 13 # recruit while the treasury stays above the reserve / this
# Target selection and expansion (4.3).
const VAL_WEALTH := 14          # region value per wealth point ...
const VAL_LEVEL := 15           # ... per settlement level ...
const VAL_KEY := 16             # ... for a key city
const HUMAN_VALUE_PCT := 17     # regions of the players count this % of their value
# Concentration of force and support (4.4).
const ATTACK_RATIO := 18        # % of the target's defence needed to attack (formats 1-5)
const ATTACK_RATIO6 := 19       # ... (format 6 until 2026-10-22; now ATTACK_WIN: unused)
const COMMIT_PCT := 20          # commit armies until this % of the ratio is met
const SIEGE_RATIO_PCT := 21     # lay siege with this % of the ratio (and support near)
const GATHER_PCT := 22          # (6) gather a march short: within this % of a turn's march of the target
const TOWARD_PCT := 23          # (6) marches further than this % of a turn go by a waypoint
const FORCED_HELP := 24         # (6) forced march when it gets a screen there this many turns sooner
# Defence, screening and zones of control (4.5).
const SHELTER_PCT := 25         # shelter inside when our armies are below this % of the threat
const SCREEN_PCT := 26          # an army screens a threatened city if this % of the threat
const SCREEN_NEAR := 27         # (6) a city with a field army within this many cells is screened
# Sieges and relief (4.6).
const SIEGE_PATIENCE := 28      # turns past the supplies a siege is maintained before assault or lift
const SIEGE_ASSAULT_WIN := 29   # % chance to storm a siege that ran out of patience (else lift)
const RELIEF_WIN := 30          # % chance needed to relieve a besieged city (and to stay in the field)
const LIFT_WIN := 31            # lift before a stronger relief army whose odds reach this %
const IDLE_TURNS := 32          # (5, 6) an army idle this long takes a fair chance ...
const IDLE_WIN := 33            # ... of at least this % (lays siege)
# Stances: raids and hunting (4.7).
const RAID_WEALTH := 34         # raid regions of at least this wealth
const HUNT_COST := 35           # (6) points a cell, the AI's estimate of a march across country ...
const HUNT_SLACK := 36          # ... plus this
const HUNT_WIN := 37            # (6) odds to attack an enemy army in the field outside our lands
# Diplomacy (4.8).
const FIRST_WAR_TURN := 38      # no AI declares war before this turn
const FIRST_WAR_ON_PLAYERS := 39
const PLAYER_WAR_GAP := 40      # turns between AI war declarations on the players
const MAX_WARS := 41            # no new war while at war with this many factions
const WAR_CALM_TURNS := 42      # no war on a faction within this many turns of the last change
const WAR_RATIO := 43           # % of a neighbour's strength needed to consider war on it ...
const WAR_RATIO_BUSY := 44      # ... if the neighbour is already at war
const WAR_CHANCE := 45          # % per turn per eligible neighbour ...
const WAR_CHANCE_PLAYERS := 46  # ... on a player
const TRADE_WAR_DIV := 47       # ... divided by this for a trade partner
const BIG_REALM := 48           # realms above this many regions start fewer wars
const PEACE_ASK_TURNS := 49     # seek peace only after this many turns of war ...
const PEACE_ASK_PCT := 50       # ... when below this % of the enemy's strength ...
const PEACE_ASK_LONG := 51      # ... or after this many turns
const PEACE_MIN_TURNS := 52     # accept peace only after this many turns of war ...
const PEACE_ACCEPT_PCT := 53    # ... when below this % of the asker's strength ...
const PEACE_ACCEPT_LONG := 54   # ... or after this many turns ...
const PEACE_ACCEPT_REGIONS := 55  # ... or down to this many regions
const TRADE_ASK_TURNS := 56     # propose trade after this many turns of peace ...
const TRADE_ASK_CHANCE := 57    # ... with this % chance a turn
const TRADE_ACCEPT_TURNS := 58  # accept trade after this many turns of peace ...
const TRADE_ACCEPT_PCT := 59    # ... when below this % of the asker's strength
# Step 2 (Easy): behaviours a level switches off, and the deliberate mistakes.
const BUILD_CHEAPEST := 60      # build the cheapest wanted building first (1) or by priority (0)
const RECRUIT_LEAN_PCT := 61    # % chance a recruit is of the line the faction already has most of
const TARGET_NEAREST := 62      # attack targets: the ones reached this turn first, by value, defence ignored (1)
const GATHER := 63              # gather armies a march short before attacking (1) or let them arrive as they come (0)
const SCREENS := 64             # send armies to screen threatened cities (1) or not (0)
const ASSAULT_ALWAYS := 65      # storm on arrival instead of laying siege (1)
const RELIEVE := 66             # relieve our besieged cities (1) or not (0)
const STANCES := 67             # use fortify, forced march, raiding and sheltering (1) or the default stance only (0)
const OVER_RECRUIT_PCT := 68    # MK_OVER_RECRUIT: army upkeep up to this % of income that turn
const MK_BASE := 69             # MK_BASE + M_*: % chance of that mistake per roll (0: never rolled)
# (6) The mustering rule (an army taking recruits cannot march this turn):
# with every army at a recruiting city planned to march, one of at most this
# many units on a march within our lands stays to take the recruits instead
# (the others march; the recruits raise a new army).
const RECRUIT_HOLD_UNITS := MK_BASE + 5
# Step 4 (Skilled; docs/AI.md 12). 0 for Easy and Average: those levels never
# run these behaviours and never draw the RNG for them.
const SK_SUPPORT := RECRUIT_HOLD_UNITS + 1   # (6) odds count the armies within support range of the battle's cell (both sides)
const SK_HUNT_WIN := SK_SUPPORT + 1          # (6) hunt enemy field armies at these odds (with support; 0: HUNT_WIN)
const SK_RALLY := SK_SUPPORT + 2             # (6) spare armies join / stand by our strongest army within this many turns (0 off)
const SK_SAFE_WIN := SK_SUPPORT + 3          # (6) an army the enemy could attack next turn at these odds falls back to support (0 off)
const SK_SAFE_HOLD := SK_SUPPORT + 4         # (6) ... even an army holding a threatened city (1) or not (0)
const SK_SAFE_GAIN := SK_SUPPORT + 5         # (6) ... only where the enemy's odds are at least this many points lower
const SK_REACH_DEF_PCT := SK_SUPPORT + 6     # (6) a target's defence counts this % of its side's field armies that reach it next turn (0: off; measured even)
const SK_WAR_BORDER_PCT := SK_SUPPORT + 7    # war timing: their border is "weak" when their armies near it are at most this % of ours near theirs (0 off)
const SK_ONE_FRONT := SK_SUPPORT + 8         # at war on two fronts: propose peace on all but the main one (1)
const SK_WAR_WEAK_PCT := SK_SUPPORT + 9      # ... war chance x this % when their border is weak ...
const SK_WAR_GUARDED_PCT := SK_SUPPORT + 10  # ... and x this % when it is not
const SK_STAGE_SAFE := SK_SUPPORT + 11      # (6) gather armies only where the enemy's odds against them next turn stay below this % (0 off)
const SK_INTERCEPT_WIN := SK_SUPPORT + 12    # (6) hunt an army that can relieve a siege of ours at these odds (0 off)
const SK_STORM_RELIEF_WIN := SK_SUPPORT + 13 # (6) storm a siege at these odds when a relief can arrive next turn (0 off)
const SK_COUNTER_MIX := SK_SUPPORT + 14      # recruit: + this weight to spears / pikes against cavalry-heavy enemies (missiles: half, against light foot)
const SK_COUNTER_SHARE := SK_SUPPORT + 15    # ... when that arm is at least this % of the enemies' units
# The military build-up (docs/AI.md 23, October 2026). 0 at Easy: it builds
# as before (and never recruits wagons).
const BU_RANGE := SK_SUPPORT + 16            # Range level wanted at the military centre when the mix has a Range line (0 off)
const BU_WORKSHOP := SK_SUPPORT + 17         # Workshop level wanted there when the mix has engines or WAGON_MIN missile units (0 off)
const BU_BUDGET_PCT := SK_SUPPORT + 18       # % of the money above the reserve the build-up may take a turn
const BU_SAVE := SK_SUPPORT + 19             # while the build-up waits for money, nothing else is built (1)
const WAGON_MIN := SK_SUPPORT + 20           # an army with this many missile / artillery units and no wagon gets one (0 never)
# Teams (version 7): accept a "team" proposal after this many turns at peace
# with the proposer's team, when that team is at most this % of our strength
# (or we are losing a war); propose a team to a player (% chance a turn,
# when we would accept the reverse; 0: never, the default).
const TEAM_ACCEPT_TURNS := SK_SUPPORT + 21
const TEAM_ACCEPT_PCT := SK_SUPPORT + 22
const TEAM_PROPOSE := SK_SUPPORT + 23
# Heroes and agents (docs/CAMPAIGN.md): CHAR_HERO raises a hero for each army
# of at least this many units when the money allows (0: never; Easy);
# CHAR_DIPLOMAT (1) raises a diplomat for the main army. Never an assassin.
const CHAR_HERO := SK_SUPPORT + 24
const CHAR_DIPLOMAT := SK_SUPPORT + 25
# Odds as win chances (format 6; docs/AI.md 12.1, 2026-10-22): the formula's
# predicted chance (CBattle.odds_of, the pack's WIN_EXP curve), not a
# strength ratio, so a threshold keeps its meaning when the curve is refitted.
# Each is shifted 10 points by the aggression setting (cai.gd _att / _ret).
const ATTACK_WIN := SK_SUPPORT + 26   # (6) assault / storm a siege / sally / land when the attackers' chance is at least this %
const COMMIT_WIN := SK_SUPPORT + 27   # (6) ... sending armies (strongest first) until the chance reaches this %
const SIEGE_WIN := SK_SUPPORT + 28    # (6) lay siege with the armies there now at this % (against the full siege kit) when more are coming
const SCREEN_WIN := SK_SUPPORT + 29   # (6) an army screens a threatened city when its chance as the fortified defender is at least this %
const SHELTER_WIN := SK_SUPPORT + 30  # (6) ... and shelters inside the walls when its chance there in the field is below this % (STANCES)
# Garrisons against landings (format 6 with fleets; docs/AI.md 12.2, 2026-10-23):
# a coastal city of ours counts the troops a hostile fleet can land at its
# beach as threat, as it counts the enemy armies that can march to it.
const SEA_GUARD_TURNS := SK_SUPPORT + 31  # (6) hostile fleets whose voyage to the city's beach ends within this many turns after this one (-1 off); armies leaving the landmass count a turn more
const SEA_LIFT_PCT := SK_SUPPORT + 32     # (6) ... an empty one counts this % of the strongest army of its side it can take aboard within a turn's sail
const SEA_PEACE_PCT := SK_SUPPORT + 33    # (6) ... the fleets of a faction at peace with us (no trade, no alliance) count this % (a likely war)
const FERRY_ODDS_PCT := SK_SUPPORT + 34   # (6) embark / sail to land only when the carrying fleet has at least this % of the power of each fleet at war within a turn's sail of the route (0 off)
const SEA_AWAY_PCT := SK_SUPPORT + 35     # (6) an army leaves its landmass (a sea lane, a fleet) only while each threatened region of ours there that it reaches keeps this % of its threat in defence without it (0 off)
const SEA_SCREEN := SK_SUPPORT + 36       # (6) screens and stances answer the landing threat too (1), or the armies' only (0)
# Sorties (format 6 with fleets; docs/AI.md 12.4, 2026-10-23): a docked fleet
# of ours comes out of its port to fight an enemy fleet lying off it.
const SORTIE_ODDS_PCT := SK_SUPPORT + 37  # (6) sortie against the port's blockader when our fleet has at least this % of the enemy's power at the spot (0 never)
const SORTIE_REACH := SK_SUPPORT + 38     # (6) ... an enemy fleet within BLOCKADE_CELLS + this many cells of the harbour
const SORTIE_HUNT_PCT := SK_SUPPORT + 39  # (6) ... and against one merely passing (in reach, not blockading) at this % (0 never)
# The West AI after the Caribbean batch 1 (docs/AI.md 34, 2026-10-23).
const BU_LINE_MAX := SK_SUPPORT + 40      # the build-up also raises the chain of each pack build-up line in the mix (CData.AI_BUILDUP_LINES: mortars, grenadiers) to the level its first tier needs, up to this level (0 off) ...
const BU_LINE_REGIONS := SK_SUPPORT + 41  # ... in a faction of at least this many regions
const RANGE_FIRST_PCT := SK_SUPPORT + 42  # a recruiting centre without a Range builds one first when a Range line has at least this % of the mix (0 off)
const SPECIALIST_PCT := SK_SUPPORT + 43   # a line's specialist (CData.AI_SPECIALISTS: canoe raiders, boarding grenadiers, coureurs) is raised while it is below this % of the line's units, else the line's main unit (100: always the specialist, as before)
const AMPHIB_BAND := SK_SUPPORT + 44      # amphibious recruits (the canoe raiders) muster as their own band: into an amphibious army at the settlement, else a new one; no other recruit or merge joins it (1), or as any recruit (0)
# The West AI after the Caribbean batch 2 (docs/AI.md 37, 2026-10-24).
const MIX_LIVE := SK_SUPPORT + 45         # in a pack with CData.AI_LIVE_MIX, recruiting picks the line furthest below its share among the mix lines some recruiting centre can raise now (1: a line no centre has the buildings for gives its share to the rest), or among all of them (0: such a line takes the pick and the recruit is any unit the centre allows, as before)
const CHAR_AURA_PCT := SK_SUPPORT + 46    # a hero whose row lists au_roles (the West's sea captain, shaman) only for an army whose units his aura serves are at least this % of its units (0: any army, as before; docs/AI.md 39)
const BU_LINE_TREASURY := SK_SUPPORT + 47 # a build-up step on the Barracks when a pack build-up line needs its level 3 (England's grenadiers) is paid from the whole treasury, the reserve left out (1; docs/AI.md 39), or from the money above the reserve (0, as before)
# Alliances (state format 10; campaign/cdip.gd, docs/design/campaign_rules.md
# "Diplomacy: trust, alliances and passage"): a threatened AI proposes an
# alliance (% a turn; 0 never, Easy) while it has fewer than ALLY_MAX allies,
# and refuses one past ALLY_MAX. TEAM_ACCEPT_TURNS / TEAM_ACCEPT_PCT are the
# team rule of formats 7-9 only (format 10: CDip FLOOR_TEAM, allied, fought).
const ALLY_PROPOSE := SK_SUPPORT + 48
const ALLY_MAX := SK_SUPPORT + 49
# Wars the AI can cover (state format 10 only, docs/AI.md 43, 2026-10-27; 0 at
# Easy: its random-ish wars and the unwise-war mistake stay as they were).
const WAR_COVER_PCT := SK_SUPPORT + 50     # (6) no war on g unless every region of ours that g's armies (and our current enemies') reach within WAR_COVER_TURNS holds this % of that strength: its garrison, the armies in it and our free armies that reach it this turn (0 off)
const WAR_COVER_TURNS := SK_SUPPORT + 51   # (6) ... the reach counted, in turns of march
const WAR_PARTNER_PCT := SK_SUPPORT + 52   # war on a trade partner (a treaty break: repute) needs WAR_RATIO (or _BUSY) x this / 100
const WAR_PARTNER_SOLO := SK_SUPPORT + 53  # ... and never while another war is on (1)
const WAR_ONE_AT_A_TIME := SK_SUPPORT + 54 # a second war only while every current war is winning: a region gained and none lost to that enemy in the last 5 turns, or the enemy under PEACE_ACCEPT_PCT % of our strength (1)
const STRETCH_PEACE_PCT := SK_SUPPORT + 55 # stretched (two wars, or a region lost in the last 5 turns): the war we win least asks peace below this % of the enemy's strength after PEACE_MIN_TURNS (in place of PEACE_ASK_PCT / _TURNS; 0 off)
# (2026-11-05, docs/AI.md 59) The pack's kin (CData.AI_KIN: the West's Itza and Miskito): an opportunistic
# war on a faction of the AI's own kin group needs this % of the usual ratio (WAR_RATIO / _BUSY); 100 as
# anyone else (Easy: its random-ish wars and the unwise-war mistake as before), 0 never. Above 100 the
# unwise-war mistake skips kin too. A call to arms is answered as before. Rome has no kin.
const KIN_WAR_PCT := SK_SUPPORT + 56
# (2026-11-05, docs/AI.md 61) The pack's ambitions (CData.AI_AMBITION: the West's tribes; none in Rome, so
# nothing there reads these): the treaty with the kin, the expansion along an ordered list of regions, and the
# money for its buildings. 0 off (Easy: as before).
const AMB_TREATY := SK_SUPPORT + 57      # propose a trade agreement (never an alliance) to the kin every turn, and accept the kin's trade at this much below the trust floor and without the strength test (0 off)
const AMB_TARGET_PCT := SK_SUPPORT + 58  # an attack target on the list: its value + this % for the first region, scaled down by position (the last + pct / n); the free armies march to the frontier facing the next region (0 off)
const AMB_WAR_PCT := SK_SUPPORT + 59     # an opportunistic war on the holder of the next region on the list (the first not ours, not independent, not kin): its chance x this % and tried first (the odds, pacing and cover as any war; 100 as anyone, 0 off)
const AMB_SPEND_PCT := SK_SUPPORT + 60   # the ambition's buildings (a War lodge 2 at the military centre; a Canoe yard 2 at a port when the next region lies on another landmass) may spend the treasury down to (100 - this) % of the reserve (0 off)
## (2026-11-05, docs/AI.md 63) Support the shore: a docked fleet that stays behind the mole at a landing (below the
## sortie's odds) supports the land battle for the region with its guns and crews (1), or keeps out of it (0); a
## transport that landed troops on an enemy's port stays off the beach for the battle (1) or sails (0).
const SHORE_DEF := SK_SUPPORT + 61
const SHORE_ATT := SK_SUPPORT + 62
## (2026-11-06, docs/AI.md 74) Veterancy (settings.vet; CRules.vet_*): VET_CARE: when choosing which armies to risk
## (the attack's odds and the stand-or-fall-back test, docs/AI.md 4.9) its own levelled units count this % more of
## their strength in the loss it would suffer, and merging and disbanding for debt keep the higher level first
## (0: as before); RETRAIN: a Seasoned or better tier-1 unit in an army holding at a settlement that allows its
## line's tier-2 row is retrained when the treasury stays above the recruiting reserve and a turn's upkeep (1), or
## never (0).
const VET_CARE := SK_SUPPORT + 63
const RETRAIN := SK_SUPPORT + 64
## (Targeting the works, docs/AI.md 75, 2026-11-07: a wall now takes 6-10 volleys of three batteries.) SIEGE_GUNS /
## SIEGE_GUNS3: an army about to march on an enemy town with walls 2 / walls 3 (or more) and no breach standing first
## takes wall-breaking artillery units (the stone, mortar, culverin or naval gun lines, the best tier the buildings
## allow) at a Workshop centre it stands at up to this many, while the treasury allows (the march waits that turn);
## and a siege of such a town is not stormed on the odds alone while its besiegers have fewer and no ram is built
## yet (it starves on, the patience rule as before). 0: as before.
const SIEGE_GUNS := SK_SUPPORT + 65
const SIEGE_GUNS3 := SK_SUPPORT + 66
## (2026-11-09, docs/AI.md 76) The build order reaches the roster. TRAIN_WS: while the faction faces walls (an enemy
## at war, or an independent, holds a settlement with walls 2+, or a siege of ours stands), the build-up's Workshop goal
## is raised to the level of the faction's first wall-breaking gun row (CAI.train_row: Rome's stone throwers, the West's
## culverins), up to this level, after the Workshop goal and saved for like it (0 off). GUN_MIX: while it faces walls,
## the recruit mix gives that gun line at least this weight when a recruiting centre of ours can raise it (0 off).
## BU_FUND_TURNS / BU_FUND_SAFE_PCT: the build-up's next Workshop step above BU_WORKSHOP (the siege train's level 2, the
## mortars' level 3; while the siege train is wanted, every Workshop step on the way) whose price is at most
## BU_FUND_TURNS turns of income is saved for out of recruiting: recruits keep the treasury above the full reserve plus
## that price (the fund) while the faction is safe (at peace, or its strength at least BU_FUND_SAFE_PCT % of all its
## enemies' at war together); 0 off.
const TRAIN_WS := SK_SUPPORT + 67
const GUN_MIX := SK_SUPPORT + 68
const BU_FUND_TURNS := SK_SUPPORT + 69
const BU_FUND_SAFE_PCT := SK_SUPPORT + 70
## (2026-11-09, docs/AI.md 77) Lanes trade by agreement (format 10: a sea lane between ports of two owners pays only
## with a trade agreement or an alliance; CLanes.treaty_value). LANE_TREATY_MIN: the gold a turn the lanes between our
## ports and a faction's at mere peace would bring us for a trade agreement to be worth seeking (0 off: no lane
## proposals, no lane terms in the answer); LANE_TREATY_ASK: the % chance a turn an AI proposes it to another AI so
## worth it (to a player: TRADE_ASK_CHANCE), after TRADE_ASK_TURNS of peace, neighbours or not; LANE_TREATY_TRUST: an
## AI asked for a trade agreement whose lanes bring it at least LANE_TREATY_MIN takes it this much below the trust
## floor (CDip.FLOOR_TRADE) and without the strength test (TRADE_ACCEPT_PCT).
const LANE_TREATY_MIN := SK_SUPPORT + 71
const LANE_TREATY_ASK := SK_SUPPORT + 72
const LANE_TREATY_TRUST := SK_SUPPORT + 73
## (2026-11-12, docs/AI.md 80; campaign_rules.md "Rout losses, shattered armies, landless armies") NO_RETREAT_STAND 1:
## in a fought battle (or a player's auto-resolve) a side of ours whose armies fell back once this turn already (beaten
## again they are destroyed: CRules.no_retreat "fell") stands: the battle AI never orders its withdrawal (the scenario's
## "ai_stand"), since withdrawing no longer saves the army; 0 (Easy) withdraws as before. LANDLESS_MARCH 1: a faction
## with no region (its armies attrit, CRules._landless_attrition) sends every free army at the nearest town it is at
## war with (CAI._landless6); 0: plans as before.
const NO_RETREAT_STAND := SK_SUPPORT + 74
const LANDLESS_MARCH := SK_SUPPORT + 75
## (2026-11-15, docs/AI.md 89) WALL_APPROACH 1: armies a march away from a town whose walls shut a storm on arrival
## (CAI._arrival_block) gather and march to lay siege when the siege's chance against the full kit is SIEGE_WIN (the
## storm-on-arrival chance, 0 there, no longer refuses them); 0: as before (only an army already in reach sits down).
const WALL_APPROACH := SK_SUPPORT + 76
## (2026-11-15, docs/AI.md 89) SIEGE_PEACE 1: while our armies besiege a town of g's, a long war alone is no reason for
## peace with g (we neither ask it after PEACE_ASK_LONG nor take it after PEACE_ACCEPT_LONG; being the weaker side or down
## to PEACE_ACCEPT_REGIONS still is); 0: as before.
const SIEGE_PEACE := SK_SUPPORT + 77
const N_KNOBS := SK_SUPPORT + 78

# Deliberate mistakes (docs/AI.md 4, "Deliberate mistakes (campaign)"),
# rolled with CState.rand at the decision point (cai.gd _mistake); each is a
# move a player could make under the same rules.
const M_EMPTY_CITY := 0         # an army that should hold a threatened city of ours marches off
const M_BAD_ODDS := 1           # one attack a turn below the odds the level wants
const M_OVER_RECRUIT := 2       # recruits past its income for a turn (into deficit, then the debt rules)
const M_UNWISE_WAR := 3         # declares war on a stronger neighbour
const M_NO_GARRISON := 4        # the army in a city it took last turn marches off though it is threatened
const N_MISTAKES := 5

## [knob, EASY, AVERAGE, SKILLED]. AVERAGE = the old value; EASY: docs/AI.md
## section 10, "As built: Easy"; SKILLED: section 12.
const KNOBS: Array = [
	# Economy and build order.
	[RESERVE_TURNS, 0, 1, 1],
	[BUILD_BUDGET_PCT, 100, 60, 60],
	[BUILD_CAPITAL_W, 1000, 1000, 1000],
	[WALLS_THREAT_DIV, 1, 2, 2],
	[CUT_DEBT_PCT, 90, 90, 90],
	# Army composition and recruitment.
	[UPKEEP_SHARE, 70, 70, 70],
	[WAR_SHARE, 10, 10, 10],
	[CHEST_SHARE, 10, 10, 10],
	[CHEST_SHARE_MAX, 40, 40, 40],
	[RECRUIT_BUILDING_W, 10, 10, 10],
	[RECRUIT_THREAT_DIV, 500, 500, 500],
	[RECRUIT_FRONTIER_W, 5, 5, 5],
	[RECRUIT_MAX, 1, 12, 12],
	[RECRUIT_RESERVE_DIV, 2, 2, 2],
	# Target selection and expansion.
	[VAL_WEALTH, 100, 100, 100],
	[VAL_LEVEL, 150, 150, 150],
	[VAL_KEY, 300, 300, 300],
	[HUMAN_VALUE_PCT, 100, 90, 90],
	# Concentration of force and support.
	[ATTACK_RATIO, 120, 150, 150],
	[ATTACK_RATIO6, 110, 130, 130],
	[COMMIT_PCT, 100, 130, 130],
	[SIEGE_RATIO_PCT, 50, 50, 50],
	[GATHER_PCT, 75, 75, 75],
	[TOWARD_PCT, 150, 150, 150],
	[FORCED_HELP, 1, 1, 1],
	# Defence, screening and zones of control.
	[SHELTER_PCT, 0, 70, 70],
	[SCREEN_PCT, 80, 80, 80],
	[SCREEN_NEAR, 2, 2, 2],
	# Sieges and relief.
	[SIEGE_PATIENCE, 0, 3, 3],
	[SIEGE_ASSAULT_WIN, 0, 30, 35],
	[RELIEF_WIN, 45, 55, 65],
	[LIFT_WIN, 80, 70, 65],
	[IDLE_TURNS, 3, 3, 3],
	[IDLE_WIN, 45, 55, 65],
	# Stances: raids and hunting.
	[RAID_WEALTH, 99, 4, 4],
	[HUNT_COST, 13, 13, 13],
	[HUNT_SLACK, 10, 10, 10],
	[HUNT_WIN, 50, 70, 70],
	# Diplomacy.
	[FIRST_WAR_TURN, 6, 6, 6],
	[FIRST_WAR_ON_PLAYERS, 10, 10, 10],
	[PLAYER_WAR_GAP, 8, 8, 8],
	[MAX_WARS, 2, 2, 2],
	[WAR_CALM_TURNS, 6, 6, 6],
	[WAR_RATIO, 100, 120, 120],
	[WAR_RATIO_BUSY, 80, 90, 90],
	[WAR_CHANCE, 12, 12, 12],
	[WAR_CHANCE_PLAYERS, 8, 8, 8],
	[TRADE_WAR_DIV, 2, 2, 2],
	[BIG_REALM, 8, 8, 8],
	[PEACE_ASK_TURNS, 999, 6, 6],
	[PEACE_ASK_PCT, 70, 70, 70],
	[PEACE_ASK_LONG, 999, 20, 20],
	[PEACE_MIN_TURNS, 3, 3, 3],
	[PEACE_ACCEPT_PCT, 100, 100, 100],
	[PEACE_ACCEPT_LONG, 18, 18, 18],
	[PEACE_ACCEPT_REGIONS, 2, 2, 2],
	[TRADE_ASK_TURNS, 3, 3, 3],
	[TRADE_ASK_CHANCE, 15, 15, 15],
	[TRADE_ACCEPT_TURNS, 2, 2, 2],
	[TRADE_ACCEPT_PCT, 250, 250, 250],
	[TEAM_ACCEPT_TURNS, 4, 4, 4],
	[TEAM_ACCEPT_PCT, 250, 250, 250],
	[TEAM_PROPOSE, 0, 0, 0],
	[CHAR_HERO, 0, 8, 8],
	[CHAR_DIPLOMAT, 0, 0, 1],
	# Behaviours a level switches off (Average: as before).
	[BUILD_CHEAPEST, 1, 0, 0],
	[RECRUIT_LEAN_PCT, 70, 0, 0],
	[TARGET_NEAREST, 1, 0, 0],
	[GATHER, 0, 1, 1],
	[SCREENS, 0, 1, 1],
	[ASSAULT_ALWAYS, 1, 0, 0],
	[RELIEVE, 0, 1, 1],
	[STANCES, 0, 1, 1],
	[OVER_RECRUIT_PCT, 130, 100, 100],
	# Deliberate mistakes: % per roll (Average and Skilled: never rolled).
	[MK_BASE + M_EMPTY_CITY, 50, 0, 0],
	[MK_BASE + M_BAD_ODDS, 30, 0, 0],
	[MK_BASE + M_OVER_RECRUIT, 25, 0, 0],
	[MK_BASE + M_UNWISE_WAR, 8, 0, 0],
	[MK_BASE + M_NO_GARRISON, 50, 0, 0],
	# The mustering rule (format 6).
	[RECRUIT_HOLD_UNITS, 0, 2, 2],
	# Skilled (step 4): behaviours only the Skilled level runs.
	[SK_SUPPORT, 0, 0, 1],
	[SK_HUNT_WIN, 0, 0, 75],
	[SK_RALLY, 0, 0, 2],
	[SK_SAFE_WIN, 0, 0, 65],
	[SK_SAFE_HOLD, 0, 0, 0],
	[SK_SAFE_GAIN, 0, 0, 15],
	[SK_REACH_DEF_PCT, 0, 0, 0],
	[SK_WAR_BORDER_PCT, 0, 0, 100],
	[SK_ONE_FRONT, 0, 0, 1],
	[SK_WAR_WEAK_PCT, 0, 0, 200],
	[SK_WAR_GUARDED_PCT, 0, 0, 50],
	[SK_STAGE_SAFE, 0, 0, 65],
	[SK_INTERCEPT_WIN, 0, 0, 65],
	[SK_STORM_RELIEF_WIN, 0, 0, 50],
	[SK_COUNTER_MIX, 0, 0, 20],
	[SK_COUNTER_SHARE, 0, 0, 25],
	# The military build-up and the wagon (Easy: off).
	[BU_RANGE, 0, 2, 2],
	[BU_WORKSHOP, 0, 1, 2],
	[BU_BUDGET_PCT, 0, 100, 100],
	[BU_SAVE, 0, 1, 1],
	[WAGON_MIN, 0, 3, 2],
	# Odds as win chances (format 6, 2026-10-22; docs/AI.md 12.1): attack at
	# 45 / 55 / 65 %, retreat below 20 / 30 / 35 % (LIFT_WIN, SK_SAFE_WIN and
	# SK_STAGE_SAFE are the enemy's chance: 100 less ours). Skilled never
	# shelters inside the walls (the refitted walls give an army inside no
	# more than the field: measured, docs/AI.md 12.1).
	[ATTACK_WIN, 45, 55, 65],
	[COMMIT_WIN, 45, 85, 90],
	[SIEGE_WIN, 45, 30, 35],
	[SCREEN_WIN, 20, 30, 35],
	[SHELTER_WIN, 20, 30, 0],
	# Garrisons against landings (2026-10-23; docs/AI.md 12.2): Easy counts
	# only loaded fleets that land this turn and ferries blind; Skilled counts
	# half the fleets of a neighbour at peace and never ferries past a
	# stronger navy.
	[SEA_GUARD_TURNS, 0, 0, 0],
	[SEA_LIFT_PCT, 0, 100, 100],
	[SEA_PEACE_PCT, 0, 0, 50],
	[FERRY_ODDS_PCT, 0, 80, 100],
	[SEA_AWAY_PCT, 0, 120, 150],
	[SEA_SCREEN, 0, 0, 0],
	# Sorties (2026-10-23; docs/AI.md 12.4): Easy never comes out of port;
	# Average only against a blockader it outguns by 10 %; Skilled at even
	# odds, a cell further, and against a passing fleet at 130 %.
	[SORTIE_ODDS_PCT, 0, 110, 100],
	[SORTIE_REACH, 0, 1, 2],
	[SORTIE_HUNT_PCT, 0, 0, 130],
	# The West AI after batch 1 (2026-10-23; docs/AI.md 34): Easy builds and
	# recruits as before; Average and Skilled build up to the Workshop 3 /
	# Barracks 3 the pack's build-up lines need, a Range first in a
	# musket-heavy recruiting centre, and raise a line's specialist for a
	# share of the line.
	[BU_LINE_MAX, 0, 3, 3],
	[BU_LINE_REGIONS, 0, 3, 3],
	[RANGE_FIRST_PCT, 0, 30, 30],
	[SPECIALIST_PCT, 100, 30, 30],
	[AMPHIB_BAND, 0, 1, 1],
	# (docs/AI.md 37) Easy recruits as before; Average and Skilled skip the
	# mix lines no centre can raise yet (the West: grenadiers, marines,
	# mortars, the field guns, holcan before their buildings).
	[MIX_LIVE, 0, 1, 1],
	# (docs/AI.md 39) a sea captain or a shaman only where his aura serves
	# the army (Rome's heroes have no au_roles: unchanged).
	[CHAR_AURA_PCT, 0, 34, 34],
	# (docs/AI.md 39) England's Barracks 3 (grenadiers) from the whole treasury.
	[BU_LINE_TREASURY, 0, 1, 1],
	# Alliances (format 10, 2026-10-26): Easy never proposes one.
	[ALLY_PROPOSE, 0, 15, 25],
	[ALLY_MAX, 2, 2, 2],
	# Wars the AI can cover (format 10, docs/AI.md 43, 2026-10-27): no war
	# with a region of ours open to the enemy (Average: 60 % of what reaches
	# it next turn; Skilled 80 % within two turns), a better case against a
	# trade partner, one war at a time unless winning, peace when stretched.
	[WAR_COVER_PCT, 0, 50, 60],
	[WAR_COVER_TURNS, 0, 1, 1],
	[WAR_PARTNER_PCT, 100, 105, 110],
	[WAR_PARTNER_SOLO, 0, 0, 1],
	[WAR_ONE_AT_A_TIME, 0, 1, 1],
	[STRETCH_PEACE_PCT, 0, 100, 100],
	# The pack's kin seldom fight each other (docs/AI.md 59, 2026-11-05).
	[KIN_WAR_PCT, 100, 200, 200],
	# The pack's ambitions (docs/AI.md 61, 2026-11-05): Easy as before.
	[AMB_TREATY, 0, 25, 25],
	[AMB_TARGET_PCT, 0, 100, 100],
	[AMB_WAR_PCT, 0, 150, 150],
	[AMB_SPEND_PCT, 0, 50, 50],
	# Rout losses, shattered and landless armies (2026-11-12, docs/AI.md 80): Easy still withdraws when it cannot fall back.
	[NO_RETREAT_STAND, 0, 1, 1],
	[LANDLESS_MARCH, 1, 1, 1],
	# (docs/AI.md 89) A walled town shut on arrival is approached for a siege at every level.
	[WALL_APPROACH, 1, 1, 1],
	[SIEGE_PEACE, 1, 1, 1],
	[SHORE_DEF, 0, 1, 1],
	[SHORE_ATT, 0, 1, 1],
	[VET_CARE, 0, 25, 50],
	[RETRAIN, 0, 1, 1],
	[SIEGE_GUNS, 1, 2, 3],
	[SIEGE_GUNS3, 1, 3, 3],
	# The build order reaches the roster (docs/AI.md 76, 2026-11-09): Easy as before.
	[TRAIN_WS, 0, 2, 2],
	[GUN_MIX, 0, 5, 5],
	[BU_FUND_TURNS, 0, 8, 8],
	[BU_FUND_SAFE_PCT, 0, 150, 150],
	# Lanes trade by agreement (docs/AI.md 77, 2026-11-09): Easy asks less often, for richer lanes, and trusts no less.
	[LANE_TREATY_MIN, 8, 4, 4],
	[LANE_TREATY_ASK, 20, 40, 60],
	[LANE_TREATY_TRUST, 0, 10, 10],
]

## Personality offsets [knob, CAUTIOUS, BALANCED, AGGRESSIVE] (docs/AI.md 5:
## attack odds 160 / 130 / 110 %, war appetite, raiding). Step 1: all 0.
const STYLE: Array = [
	[ATTACK_RATIO, 0, 0, 0],
	[ATTACK_RATIO6, 0, 0, 0],
	[WAR_CHANCE, 0, 0, 0],
	[WAR_CHANCE_PLAYERS, 0, 0, 0],
	[RAID_WEALTH, 0, 0, 0],
]


static var _tab: Array = []


## Campaign AI skill of faction f (see the header).
static func skill(st: Dictionary, f: int) -> int:
	var s := AVERAGE
	if f >= 0 and f < (st["factions"] as Array).size():
		var fs: Dictionary = st["factions"][f]
		if fs.has("ai_skill"):
			return clampi(int(fs["ai_skill"]), EASY, SKILLED)
	var ss: Dictionary = st.get("settings", {})
	if ss.has("ai_campaign_skill"):
		s = int(ss["ai_campaign_skill"])
	return clampi(s, EASY, SKILLED)


## Personality of faction f (BALANCED when not in the state).
static func style(st: Dictionary, f: int) -> int:
	if f >= 0 and f < (st["factions"] as Array).size():
		return clampi(int((st["factions"][f] as Dictionary).get("ai_style", BALANCED)), CAUTIOUS, AGGRESSIVE)
	return BALANCED


## Battle AI skill for faction f's armies (sim/ai_profile.gd levels; the
## same numbers): factions[f]["ai_battle_skill"], else
## settings["ai_battle_skill"], else AVERAGE. Independents (-1): the setting.
static func battle_skill(st: Dictionary, f: int) -> int:
	if f >= 0 and f < (st["factions"] as Array).size():
		var fs: Dictionary = st["factions"][f]
		if fs.has("ai_battle_skill"):
			return clampi(int(fs["ai_battle_skill"]), EASY, SKILLED)
	var ss: Dictionary = st.get("settings", {})
	return clampi(int(ss.get("ai_battle_skill", AVERAGE)), EASY, SKILLED)


## Faction f's knobs (f < 0: the default profile).
static func of(st: Dictionary, f: int) -> PackedInt32Array:
	if _tab.is_empty():
		_build()
	if f < 0:
		return _tab[AVERAGE * 3 + BALANCED]
	return _tab[skill(st, f) * 3 + style(st, f)]


## Test tool (tests/campaign_sim.gd --knob=): set knob k of skill `level`
## to v for every personality (plus its offset) for the rest of the run.
## Never called by the rules or the AI.
static func set_knob(level: int, k: int, v: int) -> void:
	if _tab.is_empty():
		_build()
	for y in 3:
		var off := 0
		for r in STYLE:
			if int(r[0]) == k:
				off = int(r[1 + y])
		var p: PackedInt32Array = _tab[level * 3 + y]
		p[k] = v + off
		_tab[level * 3 + y] = p


static func _build() -> void:
	var tab: Array = []
	for s in 3:
		var base := PackedInt32Array()
		base.resize(N_KNOBS)
		base.fill(-0x7FFFFFFF)
		for r in KNOBS:
			base[int(r[0])] = int(r[1 + s])
		for k in N_KNOBS:
			if base[k] == -0x7FFFFFFF:
				push_error("cai_profile: knob %d has no value" % k)
		for y in 3:
			var p := base.duplicate()
			for r in STYLE:
				p[int(r[0])] += int(r[1 + y])
			tab.append(p)
	_tab = tab


# ---------------------------------------------- diagnostic counters ------
# docs/AI.md 6 (campaign): what the AI did, per faction. Outside the state:
# never hashed, never read by any decision; tests/campaign_sim.gd prints them.
const C_BAD_ODDS := "attacks_bad_odds"      # attacks / assaults launched with the defence above our strength
const C_EMPTY_CITY := "cities_left_empty"   # threatened cities of ours left with no army in or near them
const C_TWO_FRONTS := "two_front_wars"      # turns at war with two or more factions
const C_SIEGE_GUNS := "siege_guns_marches"   # (docs/AI.md 75) marches held a turn to take siege guns first
const C_SIEGE_WAIT := "siege_guns_waits"      # ... storms of a walled town put off for want of guns or a ram
const C_STARVE_HOLD := "starve_holds"          # (walls with teeth) siege-turns held to starve a garrison out
const C_STARVE_PREF := "starve_prefs"          # (walls with teeth) storms put off because starving costs fewer men
const C_TRICKLED := "armies_trickled"       # attacks by a single army while another army was a turn away
# Deliberate mistakes made (M_*), in M_* order.
const C_MK_EMPTY_CITY := "mk_empty_city"
const C_MK_BAD_ODDS := "mk_bad_odds"
const C_MK_OVER_RECRUIT := "mk_over_recruit"
const C_MK_UNWISE_WAR := "mk_unwise_war"
const C_MK_NO_GARRISON := "mk_no_garrison"
const MISTAKE_KEYS: Array[String] = [C_MK_EMPTY_CITY, C_MK_BAD_ODDS, C_MK_OVER_RECRUIT, C_MK_UNWISE_WAR, C_MK_NO_GARRISON]
# Skilled behaviours (step 4), counted when the Skilled code decides them.
const C_SK_TWO_TO_ONE := "sk_two_to_one"    # attacks on an enemy field army with at least twice its strength (support counted)
const C_SK_HUNT_DECLINED := "sk_hunt_declined"  # hunts Average's odds would launch, called off for the target's support
const C_SK_INTERCEPT := "sk_relief_intercepts"  # field attacks on an army that can relieve a siege of ours next turn
const C_SK_TIMED := "sk_timed_arrivals"      # attacks where armies that started a turn apart arrive together
const C_SK_MERGE := "sk_merges"              # spare armies sent to merge into our main army before campaigning
const C_SK_RALLY := "sk_rallies"             # spare armies sent to stand within support of our main army
const C_SK_FALLBACK := "sk_fallbacks"        # armies in danger falling back to support
const C_SK_STORM_RELIEF := "sk_storms_before_relief"  # sieges stormed before a relief that could arrive next turn
# Garrisons against landings (docs/AI.md 12.2).
const C_SEA_HOLD := "sea_garrisons"          # armies kept in a coastal city of ours for a landing threat alone
const C_FERRY_REFUSED := "ferries_refused"   # transports called off: a city of ours left uncovered, or a stronger navy near the route
# Sorties (docs/AI.md 12.4).
const C_SORTIES := "sorties"                 # docked fleets sent out of port against an enemy fleet lying off it
# Wars the AI can cover (docs/AI.md 43).
const C_WAR_UNCOVERED := "wars_uncovered"    # war declarations called off: a region of ours open to the enemy
# Trade agreements (2026-11-09, lanes trade by agreement; docs/AI.md 77).
const C_TRADE_ASKS := "trade_asks"           # trade agreements an AI proposed to another AI
const C_TRADE_DEALS := "trade_deals"         # ... of those, accepted by the AI asked at once
const C_LANE_ASKS := "lane_trade_asks"       # trade agreements proposed for the lane income they unlock (LANE_TREATY_*)
const C_LANE_DEALS := "lane_trade_deals"     # ... of those, accepted at once
const COUNTER_KEYS: Array[String] = [C_BAD_ODDS, C_EMPTY_CITY, C_TWO_FRONTS, C_TRICKLED,
	C_MK_EMPTY_CITY, C_MK_BAD_ODDS, C_MK_OVER_RECRUIT, C_MK_UNWISE_WAR, C_MK_NO_GARRISON,
	C_SK_TWO_TO_ONE, C_SK_HUNT_DECLINED, C_SK_INTERCEPT, C_SK_TIMED, C_SK_MERGE, C_SK_RALLY, C_SK_FALLBACK,
	C_SK_STORM_RELIEF, C_SEA_HOLD, C_FERRY_REFUSED, C_SORTIES, C_WAR_UNCOVERED, C_SIEGE_GUNS, C_SIEGE_WAIT, C_STARVE_HOLD, C_STARVE_PREF,
	C_TRADE_ASKS, C_TRADE_DEALS, C_LANE_ASKS, C_LANE_DEALS]

static var _counters := {}


static func count(key: String, f: int, n: int = 1) -> void:
	var k := "%s:%d" % [key, f]
	_counters[k] = int(_counters.get(k, 0)) + n


## Totals per counter key (all factions), in COUNTER_KEYS order.
static func totals() -> Array[int]:
	var out: Array[int] = []
	for key in COUNTER_KEYS:
		var t := 0
		for f in 16:
			t += int(_counters.get("%s:%d" % [key, f], 0))
		out.append(t)
	return out


## Counter `key` of faction f alone.
static func counter(key: String, f: int) -> int:
	return int(_counters.get("%s:%d" % [key, f], 0))


static func reset_counters() -> void:
	_counters = {}


# ------------------------------------------------- decision log (test) ---
# tests/ai_odds_probe.gd: every attack decision of the campaign AI with the
# formula's predicted win chance (docs/AI.md 12.1). Outside the state like the
# counters: never hashed, never read by a decision; off unless a test sets
# log_on (then the extra odds are computed only for the log).
static var log_on := false
static var dlog: Array = []


## Log one decision: {k kind, f, t target region, win formula %, go 1
## launched / 0 refused, ...}; the turn is added by the caller's state.
static func note(st: Dictionary, rec: Dictionary) -> void:
	if not log_on:
		return
	rec["turn"] = int(st["turn"])
	rec["skill"] = skill(st, int(rec["f"]))
	dlog.append(rec)
