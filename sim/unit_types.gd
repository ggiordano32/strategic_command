extends RefCounted
## Unit type stats as plain integer data. The sim copies these into packed
## arrays at setup, so adding a type is a matter of adding a row here.
##
## Units of measure (all ints):
##   distances in sim units (1 m = 1024), speeds in sim units per tick (10 Hz),
##   chances in percent, hp/damage in hit points, cooldown in ticks,
##   morale on a 0..1000 scale, angles in 1/1024 of a turn.
##
## Fields:
##   cls          CLS_* behaviour class (infantry, pike, missile, cavalry)
##   sprite       view-only sprite index (see game/soldier_layer.gd)
##   sprite_set   view-only: the Blender-built sprite set it is drawn with
##                (assets/sprites atlas, tools/sprites: 1 Heavy Swords, 2
##                Spearmen, 3 Pikemen, 4 Shock Cavalry; 0 = the procedural
##                `sprite` until its own set is built; step 1d: 9 War
##                Elephant, 10 Camel, 11 Camel Archer, 12 Engine Crew)
##   engine_set   view-only: artillery, the atlas set its engines are drawn
##                with (13 Bolt Thrower, 14 Stone Thrower, 15 Scorpion; 0 =
##                the procedural engine sprite)
##   attack/defence/armour/shield/damage/reach   melee stats; shield is the %
##                chance to block a frontal melee hit
##   mshield      % chance to block a missile arriving from the frontal arc
##   m_vuln       % damage taken from missiles (horses are big, exposed targets)
##   m_down       % of missile hits that bring the soldier down outright (horses)
##   m_spen       % of the target's missile shield its missiles go through
##                (a javelin's weight drives through a shield: pilum-style)
##   ranks_reach  ranks that can strike to the front from formation (pikes)
##   mass         used by cavalry impact (rider and horse together)
##   file_sp/rank_sp  formation spacing
##   turn         max formation turn per tick (0 = turns at once)
##   brace        impact turned back on cavalry charging the braced front
##   vs_cav       melee attack and damage bonus against cavalry
##   charge       cavalry impact power at full momentum
##   sec_*        secondary weapon (pikes once disordered or hit in the flank)
##   arm_out      1: the main weapon cannot be presented at close quarters with the
##                unit out of order, nor (a pike row) to an enemy in the unit's
##                flank or rear zone: the man fights him with sec_* (battle_sim
##                ARM_OUT_ON; docs/design/battle_sim.md "Formed lines")
##   arm_atk / arm_def  to-hit / defence lost fighting with sec_* that way
##   arm_turn     ticks a man not at close quarters takes to turn and strike with
##                the main weapon at an enemy in the flank or rear, when his unit
##                is not pinned in front (0: he cannot; ARM_TURN_ON)
##   arm_turn_pen to-hit lost striking with the main weapon off the front or
##                with the unit out of order (ARM_TURN_ON)
##   line_cap     the covered man (COVER_MAX): -1 the global cap for a close
##                order unit, 0 never covered, N this row's own cap
## Melee doctrine (CLAUDE.md "every unit says how it fights hand to hand";
## docs/design/battle_sim.md "Unit melee doctrine"). Every source row states
## all five itself (a tier or a copy inherits its base's; tests/doctrine_test.gd
## fails on a row without them or with an unknown value; DEFAULTS never stand in):
##   mel_street   how it stands in a town's street (STREET_KINDS; the sim reads cover_line: BattleSim._street_shot)
##   mel_kind     the doctrine type (MEL_KINDS): sword, spear, pike, shot,
##                missile, skirm, close, cav_shock, cav_missile, crew, char,
##                beast, none. The sim reads "close" on a missile row with no
##                grenades (BattleSim CLOSE_ON: it throws on the way in and
##                fights hand to hand, never stands off)
##   mel_front    what its front rank fights with (MEL_FRONTS; the unit book line)
##   fb_kind      what it falls back on when that cannot be used (FB_KINDS):
##                "same" (it serves any way), short_sword, sword (riders after
##                the lance; the same stats in the sim), none
##   fb_pct       how good the fallback is, % of its main weapon; with arm_out and
##                no sec_* of its own the sim's sec_* weapon is fb_pct % of its
##                attack, its defence kept, the fallback's own damage (FB_DAMAGE)
##                (_build_types; fb_sec 1 marks it).
##                100 on every row without arm_out (the sim applies nothing)
##   edge_pct     a sword line's (mel_kind sword) inside a pike block's points:
##                to-hit added to its blows on a pike block from that block's
##                flank or rear zone, and to its defence against a pikeman's
##                blows while it stands there (the legionary's edge); a loose
##                close fighter's (mel_kind close or skirm): to-hit added to its
##                blows from woods on a unit out of order (BattleSim EDGE_ON)
##   m_*          missiles: range, damage, armour piercing %, ammunition per
##                soldier, reload ticks, scatter (per mille of distance, plus
##                m_spread0), flight speed per tick, arc (1 = over friends)
##   skirm        skirmish mode on by default
##   m_lead       % of a moving target's movement over the flight that the
##                shooters lead by (stone throwers lead a little short)
##   m_long       % of the along-flight error kept when it is long (stones
##                land short rather than over: a short stone ploughs into the
##                front ranks)
##   cost         recruitment cost per soldier (balance bookkeeping)
## Artillery (cls CLS_ART; the unit's soldiers are the crews, "count" in a
## scenario is crews x engines, files = engines). The engines are equipment
## (docs/DESIGN.md "Artillery"): any foot unit that takes them up works them
## with these stats (its men keep their own melee, armour and morale), and a
## battery that leaves them fights on with its own body stats at light
## infantry's pace and formation:
##   crew         crew per engine at full strength
##   crew_min     an engine with fewer crew at it falls silent
##   m_kind       1 bolt (flat, pierces along its line), 2 stone (lobbed,
##                blast plus plough along the flight direction)
##   m_ammo       shots per ENGINE (not per soldier)
##   m_reload     ticks per shot at full crew (slower with fewer crew)
##   m_min        minimum range
##   m_damage     energy of the shot; each victim takes what is left of it
##                (bolt: less shield absorption and armour; stone: armour x
##                (100 - m_ap)%), and absorbs some of it
##   m_pierce     at most this many victims per shot
##   m_plough     bolt: flight on past the aim point; stone: plough length
##   m_blast      stone: radius of the direct hit at the landing point
##   m_fear       fright per shot that hits a unit (short-lived morale loss)
##   arc          firing arc either side of the battery's facing (angle units)
##   traverse     engine traverse per tick (angle units)
##   deploy       ticks to set up (packing up takes half as long)
##   e_hp         engine hit points (wrecked at 0: melee next to it, stones)
##   m_reserve    shots per engine carried in the baggage: the Refill order
##                brings them up (one full reload)
##   m_refill     ticks of work per shot refilled at full crew
## Terrain (see docs/DESIGN.md "Terrain"):
##   climb        % of speed lost per 10% of uphill grade (cavalry and
##                packed artillery suffer most)
##   m_hgain      missile range gained per metre the shooter stands above the
##                target, in % of a metre (lost shooting uphill)
##   m_apex       flat weapons (m_arc 0): how high the missile rises at
##                mid-flight above the straight line, in % of the distance;
##                ground above that line blocks the shot
## Siege (special types, never recruited: see SPECIAL):
##   fixed        1: an engine mounted on a wall tower (garrison artillery):
##                it never moves, packs, refills or loses heart; the sim
##                places it on a tower of a walls-2/3 city (BattleSim
##                _siege_towers) and it is gone when its crew is dead or its
##                engine wrecked
## Ammunition (docs/DESIGN.md "Ammunition kinds"):
##   m_ak         the standard ammunition kind its weapon shoots (a row of
##                AMMO, -1 none); special kinds ride on it (AMMO "base")
##   wagon        an ammunition wagon's crew: the row of WAGONS (tier) of the
##                wagon it comes with (-1 none; docs/DESIGN.md "The
##                ammunition wagon")
##   str_pct      campaign: % of its price per man that counts as fighting
##   upkeep_pct   campaign: % of the normal upkeep (price x UPKEEP_PCT) it costs a turn (generals 0)
##                strength (auto-resolve, the AI); a wagon's crew little
## Beasts (docs/DESIGN.md "Camels and elephants"; generic: any row may use them):
##   mount        what its men ride: 0 on foot, 1 horse, 2 camel, 3 elephant
##                (the auras pick their victims by it)
##   files0       formation files at full size (0: Scenarios' table by base type)
##   acc          charge momentum gained per tick at speed (acceleration)
##   body_r       a big body's radius: missiles landing within it strike it,
##                blows reach its edge, it is never knocked down and its
##                footprint is padded by it (0: a man or a horse)
##   crew_shoot   missile shooters per soldier (an elephant's crew on its
##                back); more than one also shoot while the body fights
##   woods_pct    % of the woods' slowing it suffers (100 as its class)
##   trample_n    victims a charge impact carries on into after the first
##   trample_r    ... within this of the rider
##   trample_pct  ... each at this % of the impact
##   crush        % of a charge that still goes into a braced front (the
##                rider takes the points all the same)
##   scare_r      horse scare: enemy horse units (mount 1) this near take
##   scare_pct    ... this % of their charge power and turn rate,
##   scare_mor    ... and lose this much morale a second; a horse charging
##                a unit with a scare hits at scare_pct and loses heart
##   fear_r       fear aura: enemy units this near (but those with a fear
##   fear_horse   aura of their own) lose this much morale a second when
##   fear_foot    mounted on horses, this much otherwise
##   burn_pct     % of the morale burning drains (fire is the elephant's bane)
##   amok         1: on breaking it runs amok (erratic, tramples anyone)
##                instead of fleeing to its edge, and never rallies on its own
##   amok_r       ... it calms (the rider takes control again) once no unit of
##   amok_calm    either side has been within amok_r for amok_calm ticks
##   kill_delay   ticks from the Kill order to the driver killing his beast
##   gate_walls   it batters closed gates of cities with walls up to this
##                level like foot hack them (-1 never) ...
##   gate_pct     ... at this % of a foot soldier's rate (its own damage)
## Heroes and agents (docs/DESIGN.md "Heroes and agents"; one-man units the
## scenario's "chars" add, never counted toward holding the field):
##   char         1: a character (hero or agent) row
##   char_kind    CK_* (1 foot hero .. 4 siege hero, 5 assassin, 6 diplomat)
##   char_pct     campaign auto-resolve: his army's strength +this % (heroes)
##   ch_r         aura radius (box to box, once a second; not his own unit);
##                the siege hero's works for the whole side instead
##   au_hit       foot hero: friendly foot units' melee to-hit +this %
##   au_mor       ... and +this morale a second (up to the recovery cap)
##   au_rng       missile hero: missile units' and engines' range +this % ...
##   au_spr       ... and their scatter -this %
##   au_mom       cavalry hero: mounted units' charge impact +this % ...
##   au_rally     ... and routing mounted units +this a second toward rallying
##   au_climb     siege hero (the side): ladder climbs this % faster ...
##   au_reload    ... engines reload this % faster ...
##   au_batter    ... the ram and siege towers take this % less battering
##   au_steady    diplomat: friendly units' morale loss from fear (auras,
##                routing friends, artillery fright) cut by this %
##   fall_r       a hero falls: units within this (box to box) ...
##   fall_loss    ... of his side lose this morale at once ...
##   fall_gain    ... and of the enemy gain this
##   duel         to-hit added to each of his blows (a champion against single men)
##   unarmed      1: never strikes (the diplomat)
##   hidden       1: hidden from the enemy until he acts or an enemy is near (the assassin)
## Command (docs/DESIGN.md "The general"; generic: the fear aura inverted):
##   cmd_r        command aura: friendly units this near (box to box, once a
##                second; not the unit itself) ...
##   cmd_mor      ... in formation gain this much morale a second (also in
##                melee and under fire; up to what rest would bring back)
##   cmd_rally    ... routing gain this much more a second toward rallying
##                (with an enemy near too)
##   cmd_loss     when this unit routs or its last man falls (once a
##                battle): every other friendly unit on the field loses this
##                much morale at once ...
##   cmd_loss_r   ... and those within cmd_r this much instead
##   cmd_pct      campaign auto-resolve: its army's strength +this % while
##                it has men (the best of the army's units)
## War dogs (docs/DESIGN.md "War dogs"; generic: any row may use them):
##   pack_n       a handler unit: dogs per man in the pack it carries (0 none);
##                the pack is a unit of row pack_type the sim keeps off the
##                field until the Release order (BattleSim ORDER_RELEASE)
##   pack_type    the pack's row (built from "pack_key"; -1 none)
##   pack_r       release range: a target unit at most this far (box to box)
##   return_r     a released pack: once no enemy unit has been within this
##   return_t     ... for this many ticks (and it has no live target), it runs
##                back to its handlers and rejoins the pack (absorbed)
##   nobreak      1: it never routs (its morale only counts for show)
##   scare_am     the scare (scare_*) strikes any enemy unit whose armour is
##                at most this (horses or not); -1: horses only (camels)
##   as_cav       1: spears' vs_cav bonus applies against it as against riders
##   chase        1: on an attack its anchor runs on into its target whatever
##                the target does (a skirmisher falling back, as a router),
##                not waiting for its men to come within reach (a pack)
## Light artillery (docs/DESIGN.md "Light artillery"; generic):
##   carried      1: a battery whose engines its crews carry (scorpions): its
##                pace (walk) and set-up time (deploy) already say how it
##                moves; the AI reads it (never the sim): it marches with the
##                assault, sets up in its own range of the attacked gate and
##                shoots the men on the wall, and it does not count as a
##                battery that batters the gate down (sim/siege_ai.gd)

## Firearms (docs/DESIGN.md "Firearms"; the West pack, slice 2a; generic):
##   m_gun        1: a powder weapon. A missile unit (foot or rider) fires it
##                in volleys: every loaded man in formation fires on the same
##                tick, then the whole unit reloads (m_reload ticks; at half
##                speed on the move; riders fire on the move, foot do not);
##                a volley that reaches a unit frightens it once (m_fear,
##                +50 % on riders; BattleSim gun_on). On artillery rows it
##                only marks the engine as a gun for the view (smoke, flash,
##                cannon sound); engines shoot as their m_kind says.
##   m_volley_r   fire at will: no volley at a target further than this
##                (0: 70 % of m_range) unless it is coming on or the unit
##                was ordered to attack it
##   m_obj        bolts: % of a bolt's damage to gates, towers and rams (a
##                roundshot breaches what a bolt only chips)
##   m_spread2    soldier missiles: more scatter, per mille of the distance
##                per 100 m of it (grows with the square: a smoothbore ball
##                is fair at 60 m and wild at 100 m)
## Cover (docs/DESIGN.md "Cover and line of sight"; West slice 2b; generic):
##   cover        1: its men use what the ground gives (woods, rocks and
##                cliffs, house corners, walls, hedges): in or right behind
##                it they take far fewer missiles and balls (by the kind of
##                cover), go to ground when they stand still there (fewer
##                still, slower to get going) and shoot out of their own
##                woods' edge or round their rock. 0 (line troops): only
##                what everyone gets (the trees' and the battlements' share).
## Packs: "pack" (display and pickers only, never read by the sim): "west"
## for the West pack's rows; absent: "rome". pack_of(ty).

## Display only (never read by the sim, not hashed): icon (marker / card
## symbol, see game/unit_icons.gd), role, desc, good_vs, weak_vs (unit book).

const CLS_INF := 0
const CLS_PIKE := 1
const CLS_MISSILE := 2
const CLS_CAV := 3
const CLS_ART := 4

const HEAVY := 0
const LIGHT := 1
const SPEAR := 2
const PIKE := 3
const ARCHER := 4
const JAVELIN := 5
const CAVALRY := 6
const BOLT := 7
const STONE := 8

## Defaults for every field a row may leave out.
const DEFAULTS := {
	"cls": CLS_INF, "sprite": 0, "sprite_set": 0, "engine_set": 0, "mshield": 0, "ranks_reach": 1,
	"file_sp": 1126, "rank_sp": 1331, "turn": 0, "brace": 0, "vs_cav": 0,
	"charge": 0, "sec_attack": 0, "sec_defence": 0, "sec_damage": 0,
	"sec_reach": 0, "fb_pct": 100, "edge_pct": 0, "fb_sec": 0, "arm_out": 0, "arm_atk": 0, "arm_def": 0, "arm_turn": 0, "arm_turn_pen": 0, "line_cap": -1, "m_range": 0, "m_damage": 0, "m_ap": 0, "m_ammo": 0,
	"m_reload": 0, "m_spread": 0, "m_spread0": 0, "m_speed": 1, "m_arc": 0,
	"skirm": 0, "cost": 5, "icon": 0, "m_vuln": 100, "m_down": 0, "m_lead": 100, "m_long": 100,
	"crew": 0, "crew_min": 0, "m_kind": 0, "m_min": 0, "m_pierce": 0, "m_plough": 0,
	"m_blast": 0, "m_fear": 0, "arc": 0, "traverse": 0, "deploy": 0, "e_hp": 0,
	"climb": 15, "m_hgain": 0, "m_apex": 0, "m_reserve": 0, "m_refill": 0,
	"fixed": 0, "m_ak": -1, "wagon": -1, "str_pct": 100, "upkeep_pct": 100,
	"mount": 0, "files0": 0, "acc": 4, "body_r": 0, "crew_shoot": 1, "woods_pct": 100,
	"trample_n": 1, "trample_r": 1843, "trample_pct": 60, "crush": 0,
	"scare_r": 0, "scare_pct": 100, "scare_mor": 0, "fear_r": 0, "fear_horse": 0, "fear_foot": 0,
	"burn_pct": 100, "amok": 0, "amok_r": 0, "amok_calm": 0, "kill_delay": 0, "gate_walls": -1, "gate_pct": 0,
	"cmd_r": 0, "cmd_mor": 0, "cmd_rally": 0, "cmd_loss": 0, "cmd_loss_r": 0, "cmd_pct": 0,
	"pack_n": 0, "pack_type": -1, "pack_r": 0, "return_r": 0, "return_t": 0, "nobreak": 0,
	"scare_am": -1, "as_cav": 0, "chase": 0, "carried": 0, "m_spen": 0,
	"char": 0, "char_kind": 0, "char_pct": 0, "ch_r": 0, "au_hit": 0, "au_mor": 0, "au_rng": 0,
	"au_spr": 0, "au_mom": 0, "au_rally": 0, "au_climb": 0, "au_reload": 0, "au_batter": 0,
	"au_steady": 0, "fall_r": 0, "fall_loss": 0, "fall_gain": 0, "duel": 0, "unarmed": 0, "hidden": 0,
	"sea_cq": 0,        # a character aboard steps the fleet captain's tier (CCaptain.fleet_tier); 0 for every other row
	"au_fear": 0, "au_fear_r": 0, "parley_bonus": 0,  # batch 3 hooks (a hero's fright of the enemy near him; a diplomat's bonus vs parley_vs)
	"m_gun": 0, "m_volley_r": 0, "m_obj": 100, "m_spread2": 0, "cover": 0,
	"amphib": 0,  # campaign: 1 = paddles the coastal sea at foot pace (CRules.amphibious; the general stays 0)
	"pistols": 0,   # roles step 2: a brace of this many pistols a man, fired point-blank in his first melee rounds (AB_PISTOL)
	"grenades": 0,  # roles step 2: the grenade ability's data hook for a row whose missile is not the grenade (the torch raiders' fire pots)
	"batter": 0,    # native siege (2026-10-29): 1 = the batter ability in its melee form (AB_BATTER: the men strike a gate or a palisade stretch, m_obj a blow)
	"ship": 0,      # (2026-11-05) a hull lying on the water in a land battle (SHIP_ROWS; BattleSim "ships"): fixed, never boarded
}
## Character kinds (the "char_kind" field; docs/DESIGN.md "Heroes and agents").
const CK_FOOT := 1      # Champion: foot units' to-hit and steadiness
const CK_MISSILE := 2   # Master of Archers: missile units' and engines' range and accuracy
const CK_CAV := 3       # Master of Horse: mounted units' charge and rally
const CK_SIEGE := 4     # Master Engineer: the side's ladders, engines, ram and tower
const CK_ASSASSIN := 5
const CK_DIPLOMAT := 6
## Mounts (the "mount" field).
const MOUNT_FOOT := 0
const MOUNT_HORSE := 1
const MOUNT_CAMEL := 2
const MOUNT_ELEPHANT := 3
const MOUNT_DOG := 4  # a dog: a man's small body (missiles, footprint), its own sprite

## The nine base types (tier 1 of their line). The sandbox battles use
## these; derived tier types are appended by _build_types() (see TIERS).
const BASE: Array[Dictionary] = [
	{
		"key": "heavy", "role": "line",
		"mel_kind": "sword", "mel_street": "line", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 10,  # melee doctrine
		"sprite_set": 1,
		"name": "Heavy Swords",
		"short": "Heavy",
		"icon": 0,
		"what": "Line infantry",
		"desc": "Armoured swordsmen with large shields, the backbone of the line. They win most straight fights and shrug off arrows from the front.",
		"good_vs": "Light infantry, missile troops that let them close, cavalry charging their front; about even with spearmen.",
		"weak_vs": "Pike blocks from the front, attacks on their flank or rear, cavalry charging their back.",
		"attack": 40,        # melee attack skill
		"defence": 35,       # melee defence skill
		"armour": 14,        # subtracted from weapon damage
		"shield": 40,        # % chance to block a frontal hit
		"mshield": 70,       # big shields stop most frontal missiles
		"damage": 42,        # weapon damage per hit
		"reach": 1331,       # 1.3 m
		"mass": 90,
		"walk": 133,         # 1.3 m/s
		"run": 369,          # 3.6 m/s
		"hp": 100,
		"cooldown": 11,      # ticks between swings
		"morale": 900,
		"cost": 6,
	},
	{
		"key": "light", "role": "line",
		"mel_kind": "sword", "mel_street": "line", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"sprite_set": 1,
		"name": "Light Infantry",
		"short": "Light",
		"icon": 1,
		"what": "Fast infantry",
		"desc": "Fast, lightly armoured fighters. Cheap and quick to reach a flank, but they lose a fair fight and suffer badly from arrows.",
		"good_vs": "Archers caught in melee, the flank and rear of engaged units, skirmishers they can run down.",
		"weak_vs": "Heavy infantry, any formed pike front, cavalry, archers at range.",
		"attack": 36,
		"defence": 26,
		"armour": 4,
		"shield": 15,
		"mshield": 40,
		"damage": 36,
		"reach": 1229,       # 1.2 m
		"mass": 70,
		"walk": 164,         # 1.6 m/s
		"run": 451,          # 4.4 m/s
		"hp": 85,
		"cooldown": 9,
		"morale": 600,
		"cost": 4,
		"climb": 13,
	},
	{
		"key": "spear", "role": "line",
		"mel_kind": "spear", "mel_street": "line", "mel_front": "spear", "fb_kind": "short_sword", "fb_pct": 55, "edge_pct": 0, "arm_out": 1,  # melee doctrine
		"sprite_set": 2,
		"name": "Spearmen",
		"short": "Spear",
		"icon": 2,
		"what": "Anti-cavalry infantry",
		"desc": "Steady spearmen whose second rank can also reach. Standing still in formation they brace: cavalry charging their front is thrown back.",
		"good_vs": "Cavalry (a charge into the braced front costs the riders dearly), light infantry; about even with heavy swords.",
		"weak_vs": "Pike blocks, archers and javelins, charges into their flank or rear.",
		"sprite": 1,
		"attack": 15,
		"defence": 30,
		"armour": 9,
		"shield": 35,
		"mshield": 55,
		"damage": 30,
		"reach": 2253,       # 2.2 m
		"mass": 80,
		"walk": 133,
		"run": 369,
		"hp": 90,
		"cooldown": 11,
		"morale": 780,
		"brace": 55,         # hp of impact turned back on a frontal charge
		"vs_cav": 20,
		"cost": 5,
	},
	{
		"key": "pike", "role": "line",
		"mel_kind": "pike", "mel_street": "line", "mel_front": "pike", "fb_kind": "short_sword", "fb_pct": 40, "edge_pct": 0,  # melee doctrine
		"sprite_set": 3,
		"name": "Pikemen",
		"short": "Pike",
		"icon": 3,
		"what": "Phalanx",
		"desc": "A dense block whose first four ranks all strike with 5.5 m pikes. While formed and facing the enemy, attackers are held off the points and ground down. Slow to turn; once disordered or flanked they fall back on short swords and fight poorly.",
		"good_vs": "Anything attacking its front: swords, spears, light infantry, cavalry.",
		"weak_vs": "Flank and rear attacks (pin the front, hit the side), archers, being made to turn or run, steep ground (the wall breaks up).",
		"cls": CLS_PIKE,
		"sprite": 2,
		"attack": 34,        # with the pike, formed and facing the enemy
		"defence": 40,
		"armour": 8,
		"shield": 20,        # small shield slung on the arm
		"mshield": 30,
		"damage": 30,
		"reach": 5632,       # 5.5 m: ranks 1-4 strike past the front
		"ranks_reach": 4,
		"mass": 80,
		"walk": 123,         # 1.2 m/s
		"run": 307,          # 3.0 m/s
		"hp": 90,
		"cooldown": 12,
		"morale": 820,
		"file_sp": 1024,     # dense: 1.0 m files
		"rank_sp": 1126,     # 1.1 m ranks
		"turn": 3,           # ~1 degree per tick: 90 degrees in ~8.5 s
		"brace": 80,
		"vs_cav": 20,
		"sec_attack": 18,    # short sword once disordered / flanked
		"sec_defence": 16,
		"sec_damage": 24,
		"sec_reach": 1024,
		"arm_out": 1,        # the short sword at close quarters off the front or out of order ...
		"arm_atk": 10,       # ... a pikeman's poor second weapon (Formed lines, 2026-11-14)
		"arm_def": 10,
		"arm_turn": 40,      # unengaged ranks turn and strike with the pike in 4 s ...
		"arm_turn_pen": 20,  # ... at this to-hit off the front
		"cost": 5,
		"climb": 17,         # a dense block keeps its order with effort
	},
	{
		"key": "archer", "role": "missile",
		"mel_kind": "missile", "mel_street": "loose", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"name": "Archers",
		"short": "Archer",
		"icon": 4,
		"what": "Missile infantry",
		"desc": "Long-range bowmen who shoot over friendly units and hills and lead moving targets. Deadly to light troops, to cavalry caught in the open and to anything shot in the flank or rear; big shields stop most arrows from the front. From a hill they outrange archers below. They keep shooting their chosen target, so cavalry can slip in while they are busy. Weak in melee.",
		"good_vs": "Light infantry, pikemen, cavalry in the open, exposed flanks.",
		"weak_vs": "Cavalry that reaches them while they shoot at something else, heavy infantry from the front, any melee unit that closes.",
		"cls": CLS_MISSILE,
		"sprite": 3,
		"sprite_set": 5,
		"attack": 18,
		"defence": 16,
		"armour": 3,
		"shield": 0,
		"mshield": 0,
		"damage": 24,
		"reach": 1024,
		"mass": 65,
		"walk": 154,
		"run": 410,
		"hp": 75,
		"cooldown": 11,
		"morale": 640,
		"file_sp": 1331,
		"rank_sp": 1638,
		"m_range": 140 * 1024,
		"m_damage": 30,
		"m_ap": 25,
		"m_ammo": 40,
		"m_reload": 40,       # one arrow per soldier every 4 s
		"m_spread": 45,       # 4.5% of the distance ...
		"m_spread0": 1024,    # ... plus 1 m
		"m_speed": 4608,      # 45 m/s
		"m_arc": 1,
		"cost": 5,
		"climb": 14,
		"m_hgain": 150,     # +15 m of range from 10 m higher
		"m_ak": 0,          # arrows
	},
	{
		"key": "javelin", "role": "skirmish",
		"mel_kind": "skirm", "mel_street": "loose", "mel_front": "javelin", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"name": "Javelinmen",
		"short": "Javelin",
		"icon": 5,
		"what": "Skirmishers",
		"desc": "Loose-order skirmishers throwing armour-piercing javelins at short range. By default they fall back from approaching melee troops, and they need a clear line past friendly units and over the ground: they cannot throw through a crest.",
		"good_vs": "Light infantry and archers, standing cavalry, the flanks of engaged units.",
		"weak_vs": "Heavy infantry, spearmen and pikes that close, cavalry that catches them.",
		"cls": CLS_MISSILE,
		"sprite": 4,
		"sprite_set": 6,
		"attack": 28,
		"defence": 22,
		"armour": 3,
		"shield": 20,
		"mshield": 35,
		"damage": 28,
		"reach": 1229,
		"mass": 70,
		"walk": 170,
		"run": 430,          # 4.2 m/s: light infantry (4.4) can catch them
		"hp": 80,
		"cooldown": 10,
		"morale": 500,
		"file_sp": 1843,     # loose order
		"rank_sp": 2048,
		"m_range": 40 * 1024,
		"m_damage": 42,
		"m_ap": 60,
		"m_ammo": 6,         # was 4 (8 let skirmishers kite spearmen to death too)
		"m_spen": 15,        # pilum-style: 15 % of the target's missile shield is driven through (2026-10-09)
		"m_reload": 28,
		"m_spread": 40,
		"m_spread0": 717,
		"m_speed": 2253,      # 22 m/s
		"m_arc": 0,           # thrown flat: needs a clear line past friends
		"skirm": 1,
		"cover": 1,           # skirmishers use the ground (slice 2b)
		"cost": 4,
		"climb": 13,
		"m_hgain": 100,
		"m_apex": 10,       # thrown in a low arc: clears a man-high bump, not a crest
		"m_ak": 1,          # javelins
	},
	{
		"key": "cav", "role": "horse_shock",
		"mel_kind": "cav_shock", "mel_street": "column", "mel_front": "lance", "fb_kind": "sword", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"sprite_set": 4,
		"name": "Shock Cavalry",
		"short": "Cav",
		"icon": 6,
		"what": "Shock cavalry",
		"desc": "Heavy horsemen. A charge at full speed rolls on rider by rider until the whole front rank has struck, knocking soldiers down and killing them; devastating into a flank or rear, into missile troops and artillery. Into the front of steady, shielded infantry a charge hurts but does not win: the shields take much of it, the ranks behind hold the men up and they strike back at the horses. Once stuck in melee the charge is spent: pull out (turning away costs a few riders) and charge again after a good run-up. Horses are big targets for archers.",
		"good_vs": "Missile troops, artillery, light infantry, skirmishers, the flanks and rear of engaged units, routers.",
		"weak_vs": "Braced spears and pike fronts (the charge is turned back), the front of heavy infantry (a costly grind), charging uphill, archers shooting at them in the open, long melee with heavy infantry.",
		"cls": CLS_CAV,
		"sprite": 5,
		"mount": MOUNT_HORSE,
		"attack": 36,
		"defence": 28,
		"armour": 10,
		"shield": 20,
		"mshield": 15,
		"damage": 32,
		"reach": 1638,       # 1.6 m
		"mass": 400,
		"walk": 215,         # 2.1 m/s
		"run": 840,          # 8.2 m/s
		"hp": 150,
		"cooldown": 10,
		"morale": 760,
		"file_sp": 2048,
		"rank_sp": 3072,
		"charge": 70,
		"turn": 16,          # ~5.6 degrees per tick: 90 degrees in 1.6 s
		"m_vuln": 120,       # arrows find the horse ...
		"m_down": 9,         # ... and 9% of hits bring it down
		"cost": 10,
		"climb": 24,         # horses labour uphill
	},
	{
		"key": "bolt", "role": "guns_field",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"name": "Bolt Throwers",
		"short": "Bolts",
		"icon": 7,
		"what": "Light artillery (scorpions)",
		"sprite_set": 12, "engine_set": 13,
		"desc": "Four torsion bolt throwers with their crews. They shoot flat, far and accurately; a bolt flies on along its line and can skewer several men in a row, so deep, dense formations such as pike blocks suffer most, while big shields and armour soak up much of it. Because the bolt flies flat it needs a clear line: friends in the way stop it or are hit, and a crest between engine and target stops it. Site them on a rise. Cannot shoot while moving; packing up and setting up take time, and dragging them uphill is very slow. When the engines run low the crews can refill them from the baggage (one more full load), standing still and silent for a minute or more. Crews are poor fighters.",
		"good_vs": "Pike blocks and other deep formations shot along their depth, units standing in range, enemy artillery crews.",
		"weak_vs": "Cavalry and any melee troops that reach them, archers, targets behind their own line or behind a crest (blocked).",
		"cls": CLS_ART,
		"sprite": 6,
		"attack": 14,
		"defence": 14,
		"armour": 3,
		"shield": 0,
		"mshield": 0,
		"damage": 22,
		"reach": 1024,
		"mass": 70,
		"walk": 82,          # 0.8 m/s with the engines on the move
		"run": 400,          # crews running away (routing) are faster
		"hp": 75,
		"cooldown": 12,
		"morale": 450,       # gun crews break easily when attacked
		"file_sp": 7 * 1024, # engine spacing
		"rank_sp": 1229,
		"turn": 2,           # the battery turns ~0.7 degrees per tick
		"crew": 4,
		"crew_min": 2,
		"m_kind": 1,
		"m_range": 230 * 1024,
		"m_min": 15 * 1024,
		"m_damage": 120,
		"m_ap": 80,
		"m_ammo": 11,        # bolts per engine
		"m_reserve": 11,     # one more full load in the baggage (Refill)
		"m_refill": 65,      # 6.5 s per bolt brought up at full crew (~70 s a load)
		"m_reload": 75,      # 7.5 s per bolt at full crew
		"m_spread": 10,
		"m_spread0": 300,
		"m_speed": 5632,     # 55 m/s
		"m_arc": 0,
		"m_pierce": 5,
		"m_plough": 25 * 1024,
		"m_fear": 22,        # 15 until 2026-10-09 (a struck unit is also pinned 0.8 s: BattleSim.PIN_TICKS)
		"arc": 71,           # +-25 degrees
		"traverse": 3,       # ~1 degree per tick
		"deploy": 60,        # 6 s to set up, 3 s to pack up
		"e_hp": 160,
		"cost": 25,
		"climb": 40,         # dragging engines uphill is slow
		"m_hgain": 60,
		"m_apex": 2,        # flat: any crest between engine and target stops it
		"m_ak": 2,          # bolts
	},
	{
		"key": "stone", "role": "guns_siege",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"name": "Stone Throwers",
		"short": "Stones",
		"icon": 8,
		"what": "Heavy artillery (onagers)",
		"sprite_set": 12, "engine_set": 14,
		"desc": "Three onagers lobbing heavy stones over friendly troops and hills at very long range. They aim at the near face of the target and land short rather than over, so a stone that misses still bounces on into the front ranks, knocking soldiers down, and the unit hit is shaken for a few seconds. They lead a steadily moving target a little, but small or loose targets are mostly missed. Slow to reload; when they run low the crews can refill them from the baggage (one more full load), standing still and silent for a minute or more. Cannot shoot at close range or while moving; packing up and setting up take time. Crews are poor fighters.",
		"good_vs": "Large, dense units, standing or marching steadily, enemy artillery, wavering units (the fright can tip them).",
		"weak_vs": "Cavalry and any melee troops that reach them, small, loose or fast-moving targets, anything inside the minimum range.",
		"cls": CLS_ART,
		"sprite": 6,
		"attack": 14,
		"defence": 14,
		"armour": 3,
		"shield": 0,
		"mshield": 0,
		"damage": 22,
		"reach": 1024,
		"mass": 70,
		"walk": 72,          # 0.7 m/s with the engines on the move
		"run": 400,
		"hp": 75,
		"cooldown": 12,
		"morale": 450,
		"file_sp": 10 * 1024,
		"rank_sp": 1229,
		"turn": 2,
		"crew": 6,
		"crew_min": 3,
		"m_kind": 2,
		"m_range": 290 * 1024,
		"m_min": 60 * 1024,
		"m_damage": 130,
		"m_ap": 50,
		"m_ammo": 15,        # stones per engine
		"m_reserve": 15,     # one more full load in the baggage (Refill)
		"m_refill": 60,      # 6 s per stone brought up at full crew (~90 s a load)
		"m_reload": 150,     # 15 s per stone at full crew
		"m_spread": 48,      # 4.8% of the distance ...
		"m_spread0": 1536,   # ... plus 1.5 m
		"m_speed": 2867,     # 28 m/s: up to ~10 s in the air
		"m_arc": 1,
		"m_lead": 90,        # leads a steadily moving target, a little short
		"m_long": 50,        # long errors halved: stones fall short rather than over
		"m_pierce": 6,
		"m_plough": 9 * 1024,
		"m_blast": 900,
		"m_fear": 60,
		"arc": 57,           # +-20 degrees
		"traverse": 2,
		"deploy": 120,       # 12 s to set up, 6 s to pack up
		"e_hp": 260,
		"cost": 30,
		"climb": 45,
		"m_hgain": 150,
		"m_ak": 3,          # stones
	},
]


## ------------------------------------------------------------ unit tiers ---
## Every core line (the seven non-artillery base types) has three tiers,
## unlocked in the campaign by the level of the military building that
## trains it. Tier 1 is the base type itself; tiers 2 and 3 are derived rows:
## the base row plus the tier's stat changes (TIER_DELTA), the row's own
## extra changes ("add"), its own name, and a recruitment price of the base
## unit's price times the line's tier percentage (TIER_PRICE, plus the
## row's "price_add"). Faction-flavoured elites are derived
## the same way (a little character in "add"). Artillery has one tier.
## Derived rows carry "base" (base type index), "tier" and "line"; base rows
## get tier 1 and base = themselves. Rows are appended after the nine base
## types, so base type indices (and every sandbox battle) are unchanged.

## Default unit size per base type (soldiers; artillery: crews). Mirrors
## sim/scenarios.gd SIZE (which cannot be preloaded here).
const BASE_SIZE := [100, 100, 100, 120, 80, 60, 60, 16, 18]
## Line name per base type (campaign rosters and buildings use these).
const LINES := ["heavy", "light", "spear", "pike", "archer", "javelin", "cav", "bolt", "stone"]

## Stat changes per tier (added to the base row; hp/morale capped below).
const TIER_DELTA := {
	2: {"attack": 5, "defence": 5, "armour": 3, "hp": 6, "morale": 70, "damage": 2},
	3: {"attack": 10, "defence": 10, "armour": 6, "hp": 12, "morale": 140, "damage": 4},
}
## Price of tiers 2 and 3 per line, % of the base unit's price, set so a
## higher tier is roughly even with tier 1 at equal price (tests/matchups.gd
## --only=tiers): the tier bonuses are worth most to the low-attack spears
## and pikes and least to missile troops, whose numbers are their fire.
## (2026-11-26: heavy cut from 135 / 190 to 120 / 169 by the equal-gold cells of docs/design/battle_sim.md "Tiers repriced
## and two rows mended"; the West's veteran musketeers, pikemen and war band take a "price_add" instead.)
## (2026-11-28: heavy, spear 3, pike and archer set by the ten-a-side equal-gold cells, approved by the owner;
## docs/design/battle_sim.md "The tier price table at ten a side".)
const TIER_PRICE := {"heavy": [135, 182], "light": [140, 180], "spear": [153, 235],
	"pike": [120, 144], "archer": [120, 144], "javelin": [120, 160], "cav": [147, 210],
	"cav_missile": [125], "sling": [120], "musket": [125], "pistol": [140],
	"canoe": [120], "maroon": [125]}
## Attack and defence gains per line, % of TIER_DELTA: a formed pike wall
## multiplies small gains over four ranks of points.
const TIER_SKILL := {"pike": 50}

## Derived rows: key, base line, tier, name, short name, role, blurb (put in
## front of the base description), optional extra stat changes and price.
const TIERS: Array[Dictionary] = [
	{"key": "heavy2", "role": "line", "base": HEAVY, "tier": 2, "name": "Veteran Swordsmen", "short": "Vet Heavy",
		"blurb": "Trained, better-armoured swordsmen."},
	{"key": "heavy3", "role": "line", "base": HEAVY, "tier": 3, "name": "Guard Swordsmen", "short": "Guard Heavy",
		"blurb": "Picked, heavily armoured swordsmen."},
	{"key": "light2", "role": "line", "base": LIGHT, "tier": 2, "name": "Veteran Light Infantry", "short": "Vet Light",
		"blurb": "Seasoned light fighters."},
	{"key": "light3", "role": "line", "base": LIGHT, "tier": 3, "name": "Elite Light Infantry", "short": "Elite Light",
		"blurb": "The best of the light troops."},
	{"key": "spear2", "role": "line", "base": SPEAR, "tier": 2, "name": "Veteran Spearmen", "short": "Vet Spear",
		"blurb": "Drilled spearmen."},
	{"key": "spear3", "role": "line", "base": SPEAR, "tier": 3, "name": "Guard Spearmen", "short": "Guard Spear",
		"blurb": "Elite armoured spearmen."},
	{"key": "pike2", "role": "line", "base": PIKE, "tier": 2, "name": "Veteran Pikemen", "short": "Vet Pike",
		"blurb": "Drilled pikemen."},
	{"key": "pike3", "role": "line", "base": PIKE, "tier": 3, "name": "Guard Pikemen", "short": "Guard Pike",
		"blurb": "Elite pikemen."},
	{"key": "archer2", "role": "missile", "base": ARCHER, "tier": 2, "name": "Veteran Archers", "short": "Vet Archer",
		"blurb": "Practised bowmen.", "add": {"m_damage": 3}},
	{"key": "archer3", "role": "missile", "base": ARCHER, "tier": 3, "name": "Elite Archers", "short": "Elite Archer",
		"blurb": "Master bowmen.", "add": {"m_damage": 6}},
	{"key": "javelin2", "role": "skirmish", "base": JAVELIN, "tier": 2, "name": "Veteran Javelinmen", "short": "Vet Javelin",
		"blurb": "Practised skirmishers.", "add": {"m_damage": 3, "m_ammo": 1}},
	{"key": "javelin3", "role": "skirmish", "base": JAVELIN, "tier": 3, "name": "Elite Javelinmen", "short": "Elite Javelin",
		"blurb": "Expert skirmishers.", "add": {"m_damage": 6, "m_ammo": 2}},
	{"key": "cav2", "role": "horse_shock", "base": CAVALRY, "tier": 2, "name": "Veteran Cavalry", "short": "Vet Cav",
		"blurb": "Experienced horsemen on better horses.", "add": {"charge": 5}},
	{"key": "cav3", "role": "horse_shock", "base": CAVALRY, "tier": 3, "name": "Guard Cavalry", "short": "Guard Cav",
		"blurb": "Armoured noble horsemen.", "add": {"charge": 10}},
	# Faction elites.
	{"key": "principes", "sprite_set": 46, "role": "line", "base": HEAVY, "tier": 2, "name": "Principes", "short": "Principes",
		"blurb": "Roman citizens in their prime, the second line of the legion."},
	{"key": "extraordinarii", "sprite_set": 46, "role": "line", "base": HEAVY, "tier": 3, "name": "Extraordinarii", "short": "Extraord.",
		"blurb": "Picked men of the Italian allies, kept at the consul's hand.", "add": {"morale": 20}},
	{"key": "triarii", "sprite_set": 47, "role": "line", "base": SPEAR, "tier": 3, "name": "Triarii", "short": "Triarii",
		"blurb": "The legion's oldest veterans, kneeling behind their shields in the third line: 'it has come to the triarii'.",
		"add": {"morale": 60, "defence": 2}},
	{"key": "phalangites", "role": "line", "base": PIKE, "tier": 2, "name": "Phalangites", "short": "Phalangite",
		"blurb": "Macedonian levy pikemen, drilled in the sarissa phalanx."},
	{"key": "silver_shields", "role": "line", "base": PIKE, "tier": 3, "name": "Silver Shields", "short": "Silver Sh.",
		"blurb": "The argyraspides: veteran royal pikemen with silvered shields.", "add": {"armour": 2, "morale": 40}},
	{"key": "companions", "role": "horse_shock", "base": CAVALRY, "tier": 3, "name": "Companion Cavalry", "short": "Companions",
		"blurb": "The king's own heavy horse, the hammer of the Macedonian army.", "add": {"charge": 6}},
	{"key": "chaonians", "role": "line", "base": PIKE, "tier": 3, "name": "Chaonian Guard", "short": "Chaonians",
		"blurb": "Pyrrhus's royal pikemen from Chaonia.", "add": {"attack": 2}},
	{"key": "agema", "role": "horse_shock", "base": CAVALRY, "tier": 3, "name": "Agema", "short": "Agema",
		"blurb": "The royal guard cavalry of Epirus.", "add": {"defence": 2}},
	{"key": "sacred_band", "sprite_set": 48, "role": "line", "base": SPEAR, "tier": 3, "name": "Sacred Band", "short": "Sacred Band",
		"blurb": "Carthage's citizen elite: wealthy, heavily armoured spearmen sworn to stand.",
		"add": {"armour": 2, "morale": 60}, "price_add": 15},
	{"key": "hoplites", "sprite_set": 48, "role": "line", "base": SPEAR, "tier": 2, "name": "Hoplites", "short": "Hoplites",
		"blurb": "Greek citizen spearmen with the big round aspis.", "add": {"mshield": 5}},
	{"key": "picked_hoplites", "sprite_set": 48, "role": "line", "base": SPEAR, "tier": 3, "name": "Picked Hoplites", "short": "Picked Hopl.",
		"blurb": "Epilektoi: the city's chosen, full-time hoplites.", "add": {"mshield": 5}},
	{"key": "cretans", "role": "missile", "base": ARCHER, "tier": 3, "name": "Cretan Archers", "short": "Cretans",
		"blurb": "The most sought-after mercenary bowmen of the Greek world.", "add": {"m_damage": 8}},
	{"key": "scutarii", "role": "line", "base": HEAVY, "tier": 2, "name": "Scutarii", "short": "Scutarii",
		"blurb": "Iberian swordsmen with the long scutum and the falcata.", "set": {"edge_pct": 0}},
	{"key": "caetrati", "role": "line", "base": LIGHT, "tier": 2, "name": "Caetrati", "short": "Caetrati",
		"blurb": "Iberian light swordsmen with the small round caetra.", "add": {"attack": 2}},
	{"key": "warband", "role": "shock", "base": LIGHT, "tier": 2, "name": "Gallic Warband", "short": "Warband",
		"blurb": "Gallic warriors who come on in a furious rush.", "add": {"damage": 4, "defence": -2},
		"set": {"mel_kind": "close", "mel_street": "line"}},
	{"key": "gallic_nobles", "role": "line", "base": HEAVY, "tier": 3, "name": "Gallic Nobles", "short": "Nobles",
		"blurb": "Mailed Gallic nobles and their sworn retainers.", "set": {"edge_pct": 0}},
	{"key": "noble_cav", "role": "horse_shock", "base": CAVALRY, "tier": 3, "name": "Noble Cavalry", "short": "Noble Cav",
		"blurb": "Gallic nobles on horseback in mail shirts."},
	# Rome's own horse (the cav2 / cav3 numbers under their own names and the equites set).
	{"key": "equites", "sprite_set": 49, "role": "horse_shock", "base": CAVALRY, "tier": 2, "name": "Equites", "short": "Equites",
		"blurb": "Roman citizen cavalry: the richer men of the census, mailed, with spear and parma.", "add": {"charge": 5}},
	{"key": "equites_extra", "sprite_set": 49, "role": "horse_shock", "base": CAVALRY, "tier": 3, "name": "Equites Extraordinarii", "short": "Eq. Extraord.",
		"blurb": "The picked horse of the Italian allies, kept at the consul's hand.", "add": {"charge": 10}},
]

## Siege types (docs/DESIGN.md "Siege equipment and wall towers"): never
## recruited (line "siege", in no roster or picker), appended after the
## tier rows so every other index is unchanged. The towers' engines are
## placed by the sim on a walls-2/3 city's towers (ladders and the ram are
## not units: BattleSim's siege equipment objects). base = the row itself;
## size = its crew.
const SPECIAL: Array[Dictionary] = [
	{
		"key": "tower_bolt", "role": "guns_field",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"name": "Tower Bolt Thrower",
		"short": "Tower",
		"icon": 7,
		"what": "Wall tower artillery (walls 2-3)",
		"sprite_set": 12, "engine_set": 13,
		"desc": "A bolt thrower mounted on a tower of the city wall, with a crew of four. It shoots flat bolts down at anyone approaching the wall: rams, ladder parties, men at the gate, batteries. It cannot move and turns all the way round. A fixed load of bolts (half as many again with a workshop in the city). Gone when its crew is shot down or its tower is battered by enemy artillery (a few stones, many bolts).",
		"good_vs": "Rams and men at the gate, ladder parties, batteries in range.",
		"weak_vs": "Enemy stone throwers, archers picking off its crew.",
		"cls": CLS_ART,
		"sprite": 6,
		"fixed": 1,
		"attack": 14, "defence": 16, "armour": 4, "shield": 0, "mshield": 0, "damage": 22,
		"reach": 1024, "mass": 70, "walk": 82, "run": 200, "hp": 80, "cooldown": 12, "morale": 1000,
		"file_sp": 7 * 1024, "rank_sp": 1229, "turn": 0,
		"crew": 4, "crew_min": 2, "m_kind": 1, "m_range": 180 * 1024, "m_min": 5 * 1024,
		"m_damage": 120, "m_ap": 80, "m_ammo": 20, "m_reload": 60, "m_spread": 10, "m_spread0": 300,
		"m_speed": 5632, "m_arc": 0, "m_pierce": 5, "m_plough": 25 * 1024, "m_fear": 15,
		"arc": 512, "traverse": 6, "deploy": 1, "e_hp": 900, "cost": 0, "size": 4,
		"m_hgain": 60, "m_apex": 2, "m_ak": 2,
	},
	{
		"key": "tower_stone", "role": "guns_siege",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"name": "Tower Stone Thrower",
		"short": "Tower St.",
		"icon": 8,
		"what": "Wall tower artillery (walls 3)",
		"sprite_set": 12, "engine_set": 14,
		"desc": "An onager mounted on one of the two biggest towers of a walls-3 city, with a crew of six. It lobs stones far out over the approach: at batteries, at the ram, at the army forming up. It cannot move and turns all the way round. A fixed load of stones (half as many again with a workshop in the city). Gone when its crew is shot down or its tower is battered by enemy artillery.",
		"good_vs": "Batteries and big formations standing in range, the ram.",
		"weak_vs": "Small or moving targets, anything close under the wall.",
		"cls": CLS_ART,
		"sprite": 6,
		"fixed": 1,
		"attack": 14, "defence": 16, "armour": 4, "shield": 0, "mshield": 0, "damage": 22,
		"reach": 1024, "mass": 70, "walk": 72, "run": 200, "hp": 80, "cooldown": 12, "morale": 1000,
		"file_sp": 10 * 1024, "rank_sp": 1229, "turn": 0,
		"crew": 6, "crew_min": 3, "m_kind": 2, "m_range": 280 * 1024, "m_min": 30 * 1024,
		"m_damage": 130, "m_ap": 50, "m_ammo": 12, "m_reload": 150, "m_spread": 48, "m_spread0": 1536,
		"m_speed": 2867, "m_arc": 1, "m_lead": 90, "m_long": 50, "m_pierce": 6, "m_plough": 9 * 1024,
		"m_blast": 900, "m_fear": 60, "arc": 512, "traverse": 4, "deploy": 1, "e_hp": 1200, "cost": 0,
		"size": 6, "m_hgain": 150, "m_ak": 3,
	}
]

## Ammunition wagons (docs/DESIGN.md "The ammunition wagon"): recruited
## units (line "siege", the Workshop; appended after SPECIAL so every other
## index is unchanged) whose men are the crew of a wagon (WAGONS row
## "wagon"): unarmed but for knives, they pull, drive and guard it. The
## wagon itself is a piece of equipment in the battle (BattleSim EQ_WAGON).
const WAGON_CREW := {
	"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
	"cls": CLS_INF, "sprite": 6, "sprite_set": 12, "icon": 9, "what": "Ammunition wagon",
	"good_vs": "Nothing in a fight: it keeps the archers, javelinmen and engines shooting.",
	"weak_vs": "Anything that reaches it, above all from the flank or rear; fire missiles.",
	"attack": 8, "defence": 10, "armour": 2, "shield": 0, "mshield": 0, "damage": 14, "reach": 1024,
	"mass": 70, "walk": 133, "run": 380, "hp": 70, "cooldown": 12, "morale": 380,
	"file_sp": 1229, "rank_sp": 1331, "climb": 18,
	"str_pct": 20,  # (its price is mostly the wagon: little fighting strength)
}
const WAGON_ROWS: Array[Dictionary] = [
	{"key": "wagon", "role": "command", "name": "Hand Cart", "short": "Cart", "tier": 1, "wagon": 0, "size": 8, "cost": 25,
		"desc": "A hand cart of arrows, javelins and shot pulled by its eight men at walking pace or slower. Missile units and batteries standing near it refill from its stock (Refill). Any foot unit can take it over (tap it) and pull it, fighting badly meanwhile; it burns."},
	{"key": "wagon2", "role": "command", "name": "Ammunition Wagon", "short": "Wagon", "tier": 2, "wagon": 1, "size": 8, "cost": 40,
		"desc": "A one-horse wagon with half as much again: it keeps up with marching foot while the horse lives (a horse shot down leaves it at the crew's pace). Missile units and batteries standing near it refill from its stock (Refill). Any foot unit can take it over; it burns."},
	{"key": "wagon3", "role": "command", "name": "Supply Train", "short": "Train", "tier": 3, "wagon": 2, "size": 10, "cost": 45,
		"desc": "A two-horse wagon with more than twice the hand cart's stock that moves at a trot (one horse down: a marching pace). Missile units and batteries standing near it refill from its stock (Refill). Any foot unit can take it over; it burns."},
]
## Wagon tiers (the hand cart, one horse, two horses), all ints:
##   horses     horses in the traces (each a hit box: shot down, the wagon slows)
##   pace       speed (sim units per tick) with 0, 1, 2 horses alive
##   hp         the wagon's hit points (bolts, stones, fire)
##   horse_hp   each horse's hit points
##   stock_pct  stock carried, % of each standard kind's AMMO "wagon" amount
##              (a special kind it carries: that x the kind's share)
##   bonus_pct  auto-resolve: the army's missile and artillery strength +this %
const WAGONS: Array[Dictionary] = [
	{"horses": 0, "pace": [92, 92, 92], "hp": 600, "horse_hp": 0, "stock_pct": 100, "bonus_pct": 6},
	{"horses": 1, "pace": [92, 133, 133], "hp": 800, "horse_hp": 240, "stock_pct": 150, "bonus_pct": 9},
	{"horses": 2, "pace": [92, 133, 205], "hp": 1000, "horse_hp": 240, "stock_pct": 220, "bonus_pct": 12},
]


## Camels and elephants (docs/DESIGN.md "Camels and elephants"): recruited
## rows of their own lines (one tier), appended after the wagons so every
## other index is unchanged. Numbers chosen once from the design (shock
## cavalry as the yardstick: mass 400, charge 70, run 8.2 m/s, 90 degrees in
## 1.6 s), not tuned; each with its reason.
const BEASTS: Array[Dictionary] = [
	{
		"key": "camel", "role": "beast", "line": "camel", "name": "Camel Riders", "short": "Camels", "icon": 10, "sprite": 9, "sprite_set": 10,
		"mel_kind": "beast", "mel_street": "column", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 60, "files0": 15,
		"what": "Anti-cavalry riders",
		"desc": "Riders on camels. Slower than horsemen and weaker in the charge, but they sit high and fight foot well, and horses will not face them: enemy horsemen within 30 m lose much of their charge and turn sluggishly, losing heart while they stay, and a horse charging camels hits them weakly and shies. Slow in woods. Spears and pikes stop them like any riders.",
		"good_vs": "Horse cavalry (the scare), skirmishers and archers they catch, the flanks of engaged foot.",
		"weak_vs": "Braced spears and pikes, heavy infantry from the front, archers shooting at them in the open.",
		"cls": CLS_CAV, "mount": MOUNT_CAMEL,
		"attack": 32,       # a little below shock cavalry: a slashing sword, no lance
		"defence": 34,      # high seat: guards better against foot than a horseman (28)
		"armour": 8, "shield": 20, "mshield": 15, "damage": 30, "reach": 1638,
		"mass": 450,        # camel and rider outweigh a horse a little
		"walk": 185,        # 1.8 m/s
		"run": 666,         # 6.5 m/s (horses 8.2)
		"hp": 150, "cooldown": 10,
		"morale": 720,      # steady beasts, a little below shock cavalry's 760
		"file_sp": 2048, "rank_sp": 3277,  # longer than a horse: 3.2 m ranks
		"charge": 45,       # the design's ~45 against the horse's 70
		"turn": 12,         # ~4.2 degrees a tick: 90 degrees in ~2.1 s
		"acc": 3,           # full momentum after ~3.3 s at the run (horses 2.5 s)
		"m_vuln": 120, "m_down": 7,  # big targets, a little harder to bring down than a horse
		"cost": 9,          # a horseman's 10 less the weaker charge
		"climb": 22, "woods_pct": 150,  # sure on slopes, lost among trees
		"scare_r": 30 * 1024,  # the design's ~30 m
		"scare_pct": 70,    # horses keep 70 % of their charge and turn rate
		"scare_mor": 2,     # ... and lose 2 morale a second near them
	},
	{
		"key": "camel_archer", "role": "horse_skirmish", "line": "camel_archer", "name": "Camel Archers", "short": "Camel Arch.",
		"mel_kind": "cav_missile", "mel_street": "column", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 12, "sprite": 9, "sprite_set": 11, "size": 60, "files0": 15,
		"what": "Mounted archers on camels",
		"desc": "Archers on camels: they shoot from the saddle at a fair range, ride away from what comes for them, and scare horses like any camels (enemy horsemen within 30 m lose much of their charge and turn rate and lose heart). Weak in melee; slow in woods.",
		"good_vs": "Slow foot they can shoot and outride, horse cavalry (the scare), skirmishers.",
		"weak_vs": "Shock cavalry or camels that catch them, archers on foot (who outrange them), anything in melee.",
		"cls": CLS_MISSILE, "mount": MOUNT_CAMEL,
		"attack": 20, "defence": 24, "armour": 4, "shield": 0, "mshield": 10, "damage": 26, "reach": 1229,
		"mass": 450, "walk": 185, "run": 640,  # 6.2 m/s: lighter riders, a little slower than lancers on camels with the bows and quivers
		"hp": 140, "cooldown": 11, "morale": 620,
		"file_sp": 2048, "rank_sp": 3277, "turn": 12, "acc": 3,
		"m_range": 110 * 1024,  # a saddle bow: shorter than foot archers' 140 m
		"m_damage": 26, "m_ap": 20, "m_ammo": 30, "m_reload": 45,  # a little weaker and slower than foot archers
		"m_spread": 50, "m_spread0": 1024, "m_speed": 4608, "m_arc": 1,
		"skirm": 1,         # mounted archers keep their distance by default
		"m_vuln": 120, "m_down": 7, "cost": 8, "climb": 22, "m_hgain": 150, "m_ak": 0,
		"woods_pct": 150, "scare_r": 30 * 1024, "scare_pct": 70, "scare_mor": 2,
	},
	{
		"key": "elephant", "role": "beast", "line": "elephant", "name": "War Elephants", "short": "Elephants", "icon": 11, "sprite": 10, "sprite_set": 9,
		"mel_kind": "beast", "mel_street": "column", "mel_front": "tusks", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 12, "files0": 6,
		"what": "Shock beasts",
		"desc": "Twelve war elephants, each a driver and two javelin men on its back. Slow to get going and to turn, but a charge at full tilt bowls over whole files and breaks formations, braced spears included (the points still hurt them); horses within 25 m lose heart fast and men somewhat. Arrows and javelins only chip them; fire is their bane. They batter down the gates of towns with walls up to level 1. When they break they run amok, trampling anyone in their way, their own side included, until they find themselves alone and calm down; their drivers can be told to kill them (Kill elephant).",
		"good_vs": "Infantry lines (the charge), horse cavalry (the fear), the gates of small towns.",
		"weak_vs": "Fire missiles, skirmishers and archers who chip them from a distance, being surrounded, narrow streets; when they break they are a danger to their own side.",
		"cls": CLS_CAV, "mount": MOUNT_ELEPHANT,
		"attack": 34, "defence": 20,   # strikes well, easy to hit (a big body)
		"armour": 10,       # thick hide: blows and arrows lose a little
		"shield": 0, "mshield": 0,
		"damage": 70,       # tusks, trunk and feet
		"reach": 3072,      # 3 m: its body (1.5 m) and tusks
		"mass": 2200,       # the design's 2,000+
		"walk": 154,        # 1.5 m/s
		"run": 615,         # 6 m/s
		"hp": 2500,         # a body: some 80 sword blows through its hide; missiles chip
		"cooldown": 15, "morale": 640,
		"file_sp": 6144, "rank_sp": 8192,  # 6 m between beasts, 8 m ranks
		"charge": 85,       # above the horse's 70: its mass does the rest
		"turn": 6,          # ~2.1 degrees a tick: 90 degrees in ~4.3 s
		"acc": 2,           # full momentum after 5 s at the run (horses 2.5 s)
		"m_vuln": 100, "m_down": 0,
		"body_r": 1536,     # 1.5 m
		"crew_shoot": 2,    # two javelin men on its back (and the driver)
		"m_range": 50 * 1024, "m_damage": 36, "m_ap": 50,  # javelins thrown down from height
		"m_ammo": 16, "m_reload": 30, "m_spread": 40, "m_spread0": 717, "m_speed": 2253,
		"m_arc": 1,         # over friends, from 3 m up
		"m_hgain": 100, "m_ak": 1,
		"trample_n": 4,     # a wide knock-down: four more men after the first ...
		"trample_r": 4096,  # ... within 4 m of its middle (its body and 2.5 m) ...
		"trample_pct": 80,  # ... each at 80 % of the impact
		"crush": 50,        # half the charge still goes into braced points; shields and ranks do not stop it
		"fear_r": 25 * 1024,  # the design's ~25 m
		"fear_horse": 6,    # horses: 6 morale a second (a cavalry unit of 760 wavers in ~1 min)
		"fear_foot": 2,     # men: 2 a second
		"burn_pct": 200,    # burning drains twice the heart (20 a second while it burns)
		"amok": 1,
		"amok_r": 50 * 1024,  # alone: nobody within 50 m (the rally's safe range)
		"amok_calm": 200,   # ... for 20 s, then the driver has it in hand again
		"kill_delay": 50,   # 5 s for the driver's chisel and mallet
		"gate_walls": 1,    # gates of walls 0-1 only (iron-bound gates above)
		"gate_pct": 600,    # a beast batters like six men
		"woods_pct": 200,   # crawls through trees
		"climb": 20,
		"cost": 80,         # 960 a unit: about one and a half shock cavalry units
	},
]


## Light missile troops (docs/DESIGN.md "Missile cavalry and slingers"):
## base rows of their own lines, appended after the beasts so every other
## index is unchanged, with faction variants in LIGHT_MISSILE_TIERS (the
## tier mechanism of TIERS: TIER_DELTA, TIER_PRICE, the row's "add" and
## "price_add", on the row named by "of"). Numbers chosen once from the
## existing rows (shock cavalry, camel archers, javelinmen, archers as the
## yardsticks), not tuned; each with its reason.
const LIGHT_MISSILE: Array[Dictionary] = [
	{
		"key": "cav_jav", "role": "horse_skirmish", "line": "cav_missile", "name": "Light Horse", "short": "Lt Horse", "icon": 13, "sprite": 5, "sprite_set": 4,
		"mel_kind": "cav_missile", "mel_street": "column", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 60, "files0": 15,
		"what": "Missile cavalry",
		"desc": "Javelin riders on small, quick horses. They ride in, throw from the saddle and ride off again: by default they keep their distance from anything that comes for them, and nothing on foot can catch them. Few javelins each, so they need targets worth them. Weak in melee and no charge to speak of; horses are big targets for archers.",
		"good_vs": "Slow foot they can circle and pelt, the flanks and rear of engaged units, artillery crews, skirmishers caught in the open.",
		"weak_vs": "Shock cavalry and camels that catch them, archers and slingers (who outrange them), any melee.",
		"cls": CLS_MISSILE, "mount": MOUNT_HORSE,
		"attack": 24,       # shock cavalry 36: a javelin kept in hand, no lance
		"defence": 22,      # shock cavalry 28, camel archers 24: unarmoured, lives by not being there
		"armour": 4,        # shock cavalry 10: a helmet at most
		"shield": 20,       # the small round cavalry shield (as shock cavalry)
		"mshield": 25,      # shock cavalry 15: held up against missiles while skirmishing
		"damage": 26,       # shock cavalry 32: the javelin as a spear
		"reach": 1638,
		"mass": 330,        # shock cavalry 400: small horses, no armour
		"walk": 225,        # 2.2 m/s (shock cavalry 2.1)
		"run": 880,         # 8.6 m/s: a touch faster than shock cavalry's 8.2
		"hp": 130,          # shock cavalry 150: a smaller horse
		"cooldown": 10,
		"morale": 620,      # camel archers 620, shock cavalry 760: skirmishers, not a battle line
		"file_sp": 2048, "rank_sp": 3072,  # cavalry spacing
		"turn": 20,         # ~7 degrees a tick: 90 degrees in 1.3 s (shock cavalry 1.6 s)
		"charge": 30,       # a small charge (mounted with charge > 0: momentum as cavalry); shock cavalry 70, camels 45: no lance, light horses
		"m_vuln": 120, "m_down": 9,  # horses, as shock cavalry
		"m_range": 40 * 1024,  # the javelinmen's 40 m
		"m_damage": 38,     # javelinmen 42: thrown from a moving horse
		"m_ap": 50,         # javelinmen 60, the elephants' crew 50: less weight behind it
		"m_spen": 10,       # javelinmen 15: through a tenth of the shield
		"m_ammo": 5,        # javelinmen 6: a rider's sheaf of four or five
		"m_reload": 30,     # javelinmen 28
		"m_spread": 45,     # javelinmen 40: from the saddle
		"m_spread0": 717, "m_speed": 2253, "m_arc": 0, "m_apex": 10, "m_hgain": 100,  # thrown flat, as javelinmen
		"skirm": 1,         # keep their distance by default (as camel archers)
		"m_ak": 1,          # javelins
		"cost": 8,          # 480 a unit: the camel archers' price, shock cavalry 600
		"climb": 24,        # horses labour uphill (shock cavalry 24)
		"woods_pct": 180,   # the missile class's woods slowing x1.8 = about the cavalry's
	},
	{
		"key": "slinger", "role": "skirmish", "line": "sling", "name": "Slingers", "short": "Slingers", "icon": 14, "sprite": 3, "sprite_set": 7,
		"mel_kind": "skirm", "mel_street": "loose", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 80, "files0": 20,
		"what": "Missile infantry",
		"desc": "Light troops with slings who outrange the bow and shoot faster. A sling stone hurts unarmoured men more than an arrow but does little against armour and big shields. They shoot over friendly units and hills, and by default fall back from melee troops that come for them. Weak in melee.",
		"good_vs": "Light infantry, skirmishers, archers, javelin riders and other unarmoured troops, crews.",
		"weak_vs": "Armoured and big-shielded infantry, cavalry that reaches them, any melee unit that closes.",
		"cls": CLS_MISSILE,
		"attack": 18, "defence": 16,  # archers' 18 / 16
		"armour": 2,        # archers 3: no armour at all
		"shield": 0, "mshield": 0,
		"damage": 22,       # archers 24: a knife
		"reach": 1024, "mass": 65,
		"walk": 160,        # archers 1.5 m/s, javelinmen 1.7
		"run": 430,         # 4.2 m/s, the javelinmen's: lighter than archers (4.0)
		"hp": 75, "cooldown": 11,
		"morale": 560,      # between archers (640) and javelinmen (500)
		"file_sp": 1638, "rank_sp": 1843,  # room to whirl the sling (archers 1.3 x 1.6 m)
		"m_range": 150 * 1024,  # archers 140 m: the sling outranges the bow
		"m_damage": 28,     # archers 30 ...
		"m_ap": 0,          # ... at 25 ap: a blunt stone, armour takes its full share
		"m_ammo": 40,       # archers 40: a bag of stones
		"m_reload": 30,     # archers 40: a faster shot
		"m_spread": 50,     # archers 45: a little less accurate
		"m_spread0": 1024,
		"m_speed": 4096,    # 40 m/s (arrows 45)
		"m_arc": 1,         # lobbed over friends and hills, as arrows
		"skirm": 1,         # light troops: fall back by default (as javelinmen)
		"cover": 1,         # skirmishers use the ground (slice 2b)
		"m_hgain": 150,     # as arrows
		"m_ak": 9,          # sling stones
		"cost": 4,          # 320 a unit: archers 400 less the weak shot against armour
		"climb": 13,        # light foot (javelinmen 13)
	},
]
## Faction variants of the LIGHT_MISSILE rows ("of": the row's key): built
## like TIERS (TIER_DELTA, TIER_PRICE of the line, "add", "price_add").
const LIGHT_MISSILE_TIERS: Array[Dictionary] = [
	{"key": "numidians", "role": "horse_skirmish", "of": "cav_jav", "tier": 2, "name": "Numidian Horse", "short": "Numidians",
		"blurb": "Numidian javelin riders without saddle or bridle, the best light horse of the age.",
		"add": {"m_damage": 3, "run": 20, "turn": 2, "m_ammo": 1}, "price_add": 10},
	{"key": "tarentines", "role": "horse_skirmish", "of": "cav_jav", "tier": 2, "name": "Tarentine Horse", "short": "Tarentines",
		"blurb": "Javelin riders of the Tarentine kind, with a shield to stand off fire.",
		"add": {"m_damage": 3, "mshield": 10}},
	{"key": "gallic_horse", "role": "horse_skirmish", "of": "cav_jav", "tier": 2, "name": "Gallic Light Horse", "short": "Gallic Horse",
		"blurb": "Young Gallic riders who throw their javelins and close in readily.",
		"add": {"m_damage": 3, "attack": 3, "damage": 2}},
	{"key": "iberian_horse", "role": "horse_skirmish", "of": "cav_jav", "tier": 2, "name": "Iberian Light Horse", "short": "Iberian Horse",
		"blurb": "Iberian riders who skirmish with javelins and fight on foot or horse.",
		"add": {"m_damage": 3, "defence": 2, "armour": 1}},
	{"key": "balearic", "role": "skirmish", "of": "slinger", "tier": 2, "name": "Balearic Slingers", "short": "Balearics",
		"blurb": "Islanders raised to the sling from boyhood, the most famous slingers of the age.",
		"add": {"m_damage": 3, "m_spread": -5}, "price_add": 10},
	{"key": "rhodians", "role": "skirmish", "of": "slinger", "tier": 2, "name": "Rhodian Slingers", "short": "Rhodians",
		"blurb": "Rhodian slingers, famed for their range.",
		"add": {"m_damage": 2, "m_range": 10 * 1024}, "price_add": 10},
	{"key": "iberian_slingers", "role": "skirmish", "of": "slinger", "tier": 2, "name": "Iberian Slingers", "short": "Ib. Slingers",
		"blurb": "Native Iberian slingers.", "add": {"m_damage": 2, "attack": 2}},
]


## The general and his bodyguard (docs/DESIGN.md "The general"): one base
## row of its own line ("general"), appended after the light missile rows so
## every other index is unchanged, with faction variants in GENERAL_TIERS
## (built like LIGHT_MISSILE_TIERS, at tier 1: no TIER_DELTA, the base
## price). A small elite cavalry unit carrying the command aura (cmd_*).
## Numbers chosen once from the existing rows (Guard Cavalry, cav3, the
## yardstick: att 46, def 38, armour 16, hp 162, morale 900, charge 80;
## 60 men, 1,260), not tuned; each with its reason.
const GENERAL: Array[Dictionary] = [
	{
		"key": "general", "role": "command", "line": "general", "name": "General's Bodyguard", "short": "General", "icon": 15, "sprite": 5, "sprite_set": 4,
		"mel_kind": "cav_shock", "mel_street": "column", "mel_front": "lance", "fb_kind": "sword", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 30, "files0": 10,  # 24-32 men: half a cavalry unit, three ranks
		"what": "The general and his guard",
		"desc": "The army's commander and his picked riders. Friendly units near him stand longer under fire and in melee, and routers near him rally sooner; if he flees or falls, the whole army is shaken, the units near him most. Keep him behind the line and commit him only to finish a wavering enemy or to steady a breaking unit.",
		"good_vs": "Wavering or engaged enemy units hit in the flank, routers; steadying his own line.",
		"weak_vs": "Braced spears and pikes, missile fire, a long melee: losing him costs the army more than his men.",
		"cls": CLS_CAV, "mount": MOUNT_HORSE,
		"attack": 44,       # Guard Cavalry 46: picked riders, not a shock unit
		"defence": 40,      # Guard Cavalry 38: the best armour, guarding one man
		"armour": 16,       # Guard Cavalry's 16
		"shield": 25, "mshield": 20,  # shock cavalry 20 / 15: bigger shields held over the general
		"damage": 36,       # Guard Cavalry's 36
		"reach": 1638,
		"mass": 420,        # shock cavalry 400: armoured riders on the best horses
		"walk": 215, "run": 840,  # shock cavalry's pace (8.2 m/s): he must keep up with the wings
		"hp": 160,          # Guard Cavalry 162
		"cooldown": 10,
		"morale": 950,      # Guard Cavalry 900: the commander's own guard almost never breaks
		"file_sp": 2048, "rank_sp": 3072,
		"charge": 75,       # shock cavalry 70, Guard Cavalry 80: fewer riders on the same horses
		"turn": 16, "m_vuln": 120, "m_down": 9, "climb": 24,  # shock cavalry's
		"cost": 40,         # 1,200 a unit: Guard Cavalry's 1,260 for half the men; the aura pays for the other half
		"str_pct": 50,      # campaign strength: its riders count half its price (the rest is cmd_pct)
		"upkeep_pct": 0,    # a general costs no upkeep (decided 2026-10-09; Rome 2 generals have none)
		"cmd_r": 40 * 1024,  # 40 m: between the elephants' fear (25 m) and the rally's safe range (50 m)
		"cmd_mor": 5,       # +5 a second: cancels one routing friend near (-5) or two elephants' fear on foot (-2 each)
		"cmd_rally": 40,    # +40 a second: doubles a router's safe recovery (40), and works with an enemy near
		"cmd_loss": 120,    # -120 at once: about ten men of a 100-man unit falling together
		"cmd_loss_r": 250,  # -250 near him: a steady heavy line (900) holds, a shaken one (under 350) breaks
		"cmd_pct": 8,       # auto-resolve: the army +8 % (the design's "small percentage")
	},
]
## Faction variants of the general ("of": the base row's key), tier 1.
const GENERAL_TIERS: Array[Dictionary] = [
	{"key": "legate", "role": "command", "of": "general", "tier": 1, "name": "Legate's Guard", "short": "Legate",
		"blurb": "A Roman legate and the picked horsemen of his staff.", "add": {"defence": 2}},
	{"key": "sufet", "role": "command", "of": "general", "tier": 1, "name": "Sufet's Guard", "short": "Sufet",
		"blurb": "A Carthaginian general of the great families and his Punic noble horse.", "add": {"charge": 5}},
	{"key": "hetairoi_guard", "role": "command", "of": "general", "tier": 1, "name": "Royal Hetairoi", "short": "Hetairoi",
		"blurb": "The king and his royal squadron of Companions, who lead from the front.", "add": {"charge": 6, "attack": 2}},
	{"key": "strategos", "role": "command", "of": "general", "tier": 1, "name": "Strategos' Guard", "short": "Strategos",
		"blurb": "An elected Greek general and his mounted guard of citizens.", "add": {"mshield": 5}},
	{"key": "chieftain", "role": "command", "of": "general", "tier": 1, "name": "Chieftain's Guard", "short": "Chieftain",
		"blurb": "A chieftain and his sworn retinue, who will die before he does.", "add": {"damage": 4, "defence": -2}},
	# Never recruited: a second general's guard in one campaign army (CRules
	# _one_general) serves on as these plain riders, without the aura.
	{"key": "bodyguard", "role": "horse_shock", "of": "general", "tier": 1, "name": "Bodyguard Cavalry", "short": "Bodyguard",
		"blurb": "A second general's riders, serving under the army's commander: no command of their own.", "plain": 1},
]
## The command fields a "plain" GENERAL_TIERS row clears.
const CMD_FIELDS: Array[String] = ["cmd_r", "cmd_mor", "cmd_rally", "cmd_loss", "cmd_loss_r", "cmd_pct"]




## War dogs (docs/DESIGN.md "War dogs"): the handlers, a light foot row of
## its own line ("dogs", recruited) that carries a pack (pack_n dogs a man,
## of row pack_key), and the pack's row (line "dog_pack", never recruited:
## the sim makes the pack from the handlers). Appended after the general's
## rows so every other index is unchanged. Numbers chosen once from the
## existing rows (light infantry, javelinmen, archers, slingers as the
## yardsticks), not tuned; each with its reason.
const DOGS: Array[Dictionary] = [
	{
		"key": "dog_handlers", "role": "shock", "line": "dogs", "name": "War Dogs", "short": "Dogs", "icon": 16, "sprite": 0,
		"mel_kind": "beast", "mel_street": "line", "mel_front": "short_sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 16, "files0": 8,
		"what": "Handlers and a pack of war dogs",
		"desc": "Sixteen handlers with a pack of two dogs each. Release the pack at an enemy unit within 80 m: the dogs run it down at 9 m/s, fight until nothing is left within 30 m for 5 s, then run back to their handlers (who can release them again). The pack never breaks and frightens unarmoured troops near it. Deadly to skirmishers, archers, slingers, crews and routers; useless against armoured foot and spears, and elephants ignore them. The handlers themselves are poor fighters.",
		"good_vs": "Skirmishers, archers and slingers, artillery crews, wagons, routers (the pursuit).",
		"weak_vs": "Armoured foot and spears (the pack), elephants, any melee unit that reaches the handlers.",
		"attack": 20,       # archers 18, light infantry 36: a knife and a whip
		"defence": 18,      # archers 16
		"armour": 2,        # slingers' 2: no armour
		"shield": 10, "mshield": 20,  # a small buckler
		"damage": 22,       # slingers' knife
		"reach": 1229, "mass": 70,
		"walk": 164, "run": 451,  # light infantry's pace: they must keep up with the dogs' return
		"hp": 75,           # archers'
		"cooldown": 10,
		"morale": 520,      # javelinmen 500: they hang back while the dogs fight
		"file_sp": 1434, "rank_sp": 1638,  # loose order, room for the leashes
		"cost": 24,         # 384 a unit: slingers' 320 for the 32 dogs' bite on light troops and the pursuit, plus 16 weak men (light infantry 400)
		"climb": 13,        # light foot
		"pack_n": 2,        # two dogs a man: 32 dogs for 16 handlers
		"pack_key": "war_dogs",
		"pack_r": 80 * 1024,  # 80 m: twice the javelin's throw, about half the bow's range
	},
	{
		"key": "war_dogs", "role": "shock", "line": "dog_pack", "name": "War Dog Pack", "short": "Pack", "icon": 17, "sprite": 11,
		"mel_kind": "beast", "mel_street": "line", "mel_front": "bite", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 32, "files0": 8,
		"what": "A released pack of war dogs",
		"desc": "Mastiffs let off the leash. Fast and fierce against unarmoured men and anyone running away; they never break, but a formed line of armour, shields or spears kills them. They run back to their handlers once no enemy is near.",
		"good_vs": "Skirmishers, archers, crews, routers.",
		"weak_vs": "Armoured foot, spears, elephants.",
		"mount": MOUNT_DOG,
		"attack": 40,       # light infantry 36: the lunge of a big dog at a man's throat
		"defence": 22,      # light infantry 26: quick, but no shield and no parry
		"armour": 0, "shield": 0, "mshield": 0,
		"damage": 34,       # 31 on an archer's armour 3, 20 on heavy swords' 14 (damage less armour, no piercing)
		"reach": 922,       # 0.9 m: a bite
		"mass": 35,
		"walk": 205,        # 2 m/s at heel
		"run": 922,         # 9 m/s: faster than any rider (light horse 8.6): they catch routers and skirmishers
		"hp": 45,           # half a light infantryman's 85: one spear thrust (30 + 20 vs riders), two sword cuts or knife stabs
		"cooldown": 8,      # quick bites (light infantry 9)
		"morale": 600,      # (never breaks: nobreak)
		"file_sp": 1434, "rank_sp": 1434,  # a loose pack
		"cost": 4,          # (never recruited: the handlers' price carries the pack)
		"str_pct": 0,
		"climb": 8,         # dogs take slopes easily (light foot 13)
		"nobreak": 1,
		"return_r": 30 * 1024,  # 30 m: the elephants' calm rule shortened (amok_r 50 m): nothing within a short dash
		"return_t": 50,     # ... for 5 s
		"scare_r": 15 * 1024,  # 15 m: half the camels' horse scare
		"scare_pct": 100,   # no hold on charges or turning (that is the camels')
		"scare_mor": 4,     # 4 morale a second (camels' scare on horses 2, elephants' fear on horses 6): light troops dread dogs
		"scare_am": 4,      # light troops only: armour 4 and below (light infantry, missile troops, light horse)
		"as_cav": 1,        # spears hold them off as they hold riders (vs_cav)
		"chase": 1,         # a pack runs its quarry down, skirmishers falling back included
	},
]


## Light artillery and the belly-bow (docs/DESIGN.md "Light artillery";
## STATUS 4f.3): two base rows of their own lines, appended after the war
## dogs so every other index is unchanged. Scorpions are a battery (CLS_ART,
## engines as equipment like any battery) whose small engines the crews
## carry ("carried"); the gastraphetes a missile foot row. Numbers chosen
## once from the existing rows (Bolt Throwers, Archers, heavy bolts as the
## yardsticks), not tuned; each with its reason.
const LIGHT_ART: Array[Dictionary] = [
	{
		"key": "scorpions", "role": "guns_field", "line": "light_art", "name": "Scorpions", "short": "Scorpions", "icon": 18, "sprite": 6, "sprite_set": 12, "engine_set": 15,
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 12, "files0": 6,
		"what": "Light artillery (carried scorpions)",
		"desc": "Six small bolt engines, two men to each, light enough for the crews to carry: they march at a man's walking pace and set up or pack up in a moment, so they keep up with an assault and shoot the men on the wall above the ladders and the ram. A small bolt flies flat and true but goes through at most two men; shorter range and a lighter blow than the big bolt throwers, a faster shot, fewer bolts. Crews are poor fighters and the little engines break easily.",
		"good_vs": "Men on a wall over the gate or the ladders, archers and skirmishers in range, enemy crews.",
		"weak_vs": "Cavalry and any melee troops that reach them, big shields and armour, deep blocks (a bolt stops after two men), targets behind friends or a crest.",
		"cls": CLS_ART,
		"attack": 14, "defence": 14, "armour": 3, "shield": 0, "mshield": 0,  # Bolt Throwers' crews
		"damage": 22, "reach": 1024, "mass": 70,
		"walk": 150,         # 1.5 m/s: archers' 154 less a little for the load (Bolt Throwers drag at 0.8)
		"run": 400,          # Bolt Throwers' crews running away
		"hp": 75, "cooldown": 12,
		"morale": 450,       # Bolt Throwers' crews
		"file_sp": 4 * 1024, # engines 4 m apart (Bolt Throwers 7 m): small machines
		"rank_sp": 1229,
		"turn": 4,           # twice the heavy battery's turn: light frames
		"crew": 2,
		"crew_min": 1,       # one man can still shoot one (slower)
		"m_kind": 1,
		"m_range": 160 * 1024,  # 70 % of Bolt Throwers' 230 m, still beyond the bow (140 m)
		"m_min": 10 * 1024,  # Bolt Throwers 15 m: a short engine depresses further
		"m_damage": 90,      # 75 % of Bolt Throwers' 120 (72 until 2026-10-09: it never killed a pikeman outright)
		"m_ap": 70,          # Bolt Throwers 80, arrows 25
		"m_ammo": 8,         # Bolt Throwers 11: what two men carry with the engine
		"m_reserve": 8,      # one more load in the baggage (Refill)
		"m_refill": 40,      # 4 s a bolt (Bolt Throwers 6.5 s): light bolts
		"m_reload": 50,      # 5 s a bolt at full crew (Bolt Throwers 7.5 s)
		"m_spread": 12,      # Bolt Throwers 10: a lighter frame
		"m_spread0": 300,
		"m_speed": 5120,     # 50 m/s (Bolt Throwers 55)
		"m_arc": 0,
		"m_pierce": 2,       # at most two men (Bolt Throwers 5); heavy bolts' 140 % still 2
		"m_plough": 15 * 1024,  # Bolt Throwers 25 m
		"m_fear": 15,        # Bolt Throwers 22 (8 until 2026-10-09)
		"arc": 85,           # +-30 degrees (Bolt Throwers +-25): each engine is turned by hand
		"traverse": 6,       # twice Bolt Throwers' 3
		"deploy": 15,        # 1.5 s to set up, under a second to pack (Bolt Throwers 6 / 3 s)
		"e_hp": 60,          # Bolt Throwers 160: a small frame breaks under a few blows
		"cost": 33,          # 396 a unit: Archers and Bolt Throwers both cost 400; between them in reach and blow, so the same price
		"climb": 16,         # foot with a load (archers 14; Bolt Throwers dragged 40)
		"m_hgain": 60, "m_apex": 2,  # flat, as Bolt Throwers
		"m_ak": 2,           # bolts: heavy bolts ride on them where the faction has them
		"carried": 1,
	},
	{
		"key": "gastraphetes", "role": "missile", "line": "belly_bow", "name": "Gastraphetes", "short": "Belly-bows", "icon": 19, "sprite": 3, "sprite_set": 8,
		"mel_kind": "missile", "mel_street": "loose", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 80, "files0": 20,
		"what": "Missile infantry (belly-bows)",
		"desc": "Greek belly-bowmen: a composite bow on a stock, spanned by leaning on it with the belly, shot like a small bolt engine. Each shot outranges the bow and goes through armour, but loading takes a long time and the shot flies flat, so they need a clear line past friends and over the ground (no shooting over a crest). They stand their ground rather than skirmish. Weak in melee.",
		"good_vs": "Armoured men in the open, crews and men on walls in a clear line, archers (which they outrange).",
		"weak_vs": "Anything that closes fast (cavalry, light infantry), targets behind friends or a crest, swarms (few shots).",
		"cls": CLS_MISSILE,
		"attack": 18, "defence": 16,  # archers'
		"armour": 4,         # archers 3: citizen bowmen with a little more kit
		"shield": 0, "mshield": 0,
		"damage": 24, "reach": 1024, "mass": 70,
		"walk": 154, "run": 400,  # archers' walk; a heavier weapon to run with (archers 410)
		"hp": 75, "cooldown": 11,
		"morale": 640,       # archers'
		"file_sp": 1331, "rank_sp": 1638,  # archers'
		"m_range": 160 * 1024,  # archers 140 m: the stock bow throws further
		"m_damage": 48,      # between an arrow (30) and a scorpion bolt (72)
		"m_ap": 50,          # between arrows (25) and a scorpion bolt (70)
		"m_ammo": 20,        # archers 40: heavier missiles, half as many
		"m_reload": 100,     # 10 s a shot: 2.5 x the bow's 4 s (spanned against the belly)
		"m_spread": 30,      # archers 45: aimed along a stock
		"m_spread0": 800,
		"m_speed": 5120,     # 50 m/s (arrows 45)
		"m_arc": 0,          # flat, as bolts: needs a clear line past friends
		"m_apex": 3,         # a crest between them and the target stops it (javelins 10, bolts 2)
		"m_hgain": 100,
		"skirm": 0,
		"m_ak": 0,           # arrows (bolt-arrows): fire arrows ride on them, a wagon refills them
		"cost": 5,           # 400 a unit, archers': two thirds of the bow's damage a second (4.8 vs 7.5), paid back in range and armour piercing
		"climb": 14,         # archers'
	},
]


## Heroes and agents (docs/DESIGN.md "Heroes and agents"; STATUS 8a): one-man
## rows of their own lines, appended after the light artillery so every
## other index is unchanged. The campaign recruits them (campaign/cchars.gd,
## price_of) and the scenario's "chars" puts them in a battle. Numbers
## chosen once (Guard Cavalry and Agema, 46 / 40 / 16, the yardstick for a
## hero), not tuned; each with its reason.
const CHARS: Array[Dictionary] = [
	{
		"key": "hero_foot", "role": "command", "line": "hero_foot", "name": "Champion", "short": "Champion", "icon": 20, "sprite": 0,
		"mel_kind": "char", "mel_street": "single", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_FOOT,
		"what": "Hero: champion on foot",
		"desc": "A famous fighter on foot. Friendly foot within 40 m strike truer (+15 % to-hit) and stand longer (+3 morale a second). He never breaks and is cut down only by a crowd or a lucky shot; if he falls, his side near him (60 m) is shaken and the enemy heartened. Keep him in the second line.",
		"good_vs": "Single men: he duels any of them; steadying a foot line.",
		"weak_vs": "Being surrounded, missiles, a charge.",
		"cls": CLS_INF, "mount": MOUNT_FOOT,
		"attack": 46, "defence": 40,  # Agema's 46 / 40: the best guard rider's skill
		"armour": 16, "shield": 40, "mshield": 70,  # a guard's armour, a heavy infantryman's shield
		"damage": 44, "reach": 1331, "mass": 100,
		"walk": 164, "run": 451,  # light infantry's pace: he keeps up with any foot
		"hp": 600,          # six heavy infantrymen: only a crowd or a lucky shot cuts him down
		"cooldown": 9, "morale": 1000, "nobreak": 1,
		"cost": 1500, "str_pct": 0, "upkeep_pct": 0, "char_pct": 6,
		"ch_r": 40 * 1024,  # the general's command radius
		"au_hit": 15, "au_mor": 3,
		"fall_r": 60 * 1024, "fall_loss": 120, "fall_gain": 60,  # the general's cmd_loss near him; half of it heartens the enemy
		"duel": 35,         # DOWN_BONUS: the edge a man has on one who is down
		"climb": 13,
	},
	{
		"key": "hero_missile", "role": "command", "line": "hero_missile", "name": "Master of Archers", "short": "Archer Lord", "icon": 20, "sprite": 5,
		"mel_kind": "char", "mel_street": "single", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_MISSILE,
		"what": "Hero: master of archers (mounted)",
		"desc": "A mounted master bowman. Friendly missile units and engines within 40 m shoot 10 % further and 20 % straighter. He shoots well himself and never breaks; if he falls, his side near him is shaken. Keep him behind the archers.",
		"good_vs": "Anything in bow range; making the archers and engines near him count.",
		"weak_vs": "Cavalry that reaches him, being surrounded.",
		"cls": CLS_MISSILE, "mount": MOUNT_HORSE,
		"attack": 46, "defence": 40, "armour": 16, "shield": 20, "mshield": 40,
		"damage": 36, "reach": 1638, "mass": 420,
		"walk": 215, "run": 840,  # shock cavalry's pace
		"hp": 600, "cooldown": 10, "morale": 1000, "nobreak": 1,
		"file_sp": 2048, "rank_sp": 3072, "turn": 16, "m_vuln": 100, "m_down": 1, "climb": 24,
		"m_range": 160 * 1024,  # archers 140 m: the best bow, from the saddle
		"m_damage": 40, "m_ap": 40,  # archers 30 at 25: a heavy war arrow
		"m_ammo": 60, "m_reload": 30,  # archers 40 shots, 4 s
		"m_spread": 25, "m_spread0": 512,  # archers 45 / 1 m: a master's aim
		"m_speed": 4608, "m_arc": 1, "m_hgain": 150, "m_ak": 0,
		"cost": 1500, "str_pct": 0, "upkeep_pct": 0, "char_pct": 6,
		"ch_r": 40 * 1024, "au_rng": 10, "au_spr": 20,
		"fall_r": 60 * 1024, "fall_loss": 120, "fall_gain": 60,
	},
	{
		"key": "hero_cav", "role": "command", "line": "hero_cav", "name": "Master of Horse", "short": "Horse Lord", "icon": 20, "sprite": 5,
		"mel_kind": "char", "mel_street": "single", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_CAV,
		"what": "Hero: master of horse",
		"desc": "A great horseman. Friendly mounted units within 40 m charge 20 % harder and their routers rally faster (+40 a second). He charges with them and never breaks; if he falls, his side near him is shaken. Keep him with the cavalry reserve.",
		"good_vs": "Charging with the cavalry, rallying broken horse.",
		"weak_vs": "Braced spears, being surrounded, missiles.",
		"cls": CLS_CAV, "mount": MOUNT_HORSE,
		"attack": 46, "defence": 40, "armour": 16, "shield": 25, "mshield": 20,
		"damage": 36, "reach": 1638, "mass": 420,
		"walk": 215, "run": 840, "charge": 80,  # Guard Cavalry's charge
		"hp": 600, "cooldown": 10, "morale": 1000, "nobreak": 1,
		"file_sp": 2048, "rank_sp": 3072, "turn": 16, "m_vuln": 100, "m_down": 1, "climb": 24,
		"cost": 1500, "str_pct": 0, "upkeep_pct": 0, "char_pct": 6,
		"ch_r": 40 * 1024, "au_mom": 20, "au_rally": 40,  # the general's rally again, for riders
		"fall_r": 60 * 1024, "fall_loss": 120, "fall_gain": 60,
	},
	{
		"key": "hero_siege", "role": "command", "line": "hero_siege", "name": "Master Engineer", "short": "Engineer", "icon": 20, "sprite": 5,
		"mel_kind": "char", "mel_street": "single", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_SIEGE,
		"what": "Hero: master engineer (mounted)",
		"desc": "A master of siegecraft riding between the works. For his whole side (siege works are spread out, so not bound to a radius): ladders are climbed 25 % faster, engines reload 20 % faster, the ram and siege towers take 25 % less battering. He never breaks; if he falls, his side near him is shaken. Keep him near the batteries.",
		"good_vs": "Sieges: assaults by ladder, ram or tower, batteries.",
		"weak_vs": "Being caught alone, missiles (wall engines look for him).",
		"cls": CLS_CAV, "mount": MOUNT_HORSE,
		"attack": 46, "defence": 40, "armour": 16, "shield": 25, "mshield": 20,
		"damage": 32, "reach": 1638, "mass": 420,
		"walk": 215, "run": 840, "charge": 40,  # light horse's: he is no shock rider
		"hp": 600, "cooldown": 10, "morale": 1000, "nobreak": 1,
		"file_sp": 2048, "rank_sp": 3072, "turn": 16, "m_vuln": 100, "m_down": 1, "climb": 24,
		"cost": 1500, "str_pct": 0, "upkeep_pct": 0, "char_pct": 6,
		"au_climb": 25, "au_reload": 20, "au_batter": 25,
		"fall_r": 60 * 1024, "fall_loss": 120, "fall_gain": 60,
	},
	{
		"key": "assassin", "role": "command", "line": "assassin", "name": "Assassin", "short": "Assassin", "icon": 21, "sprite": 0,
		"mel_kind": "char", "mel_street": "single", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_ASSASSIN,
		"what": "Agent: assassin (hidden)",
		"desc": "A single man the enemy does not see until he acts or comes within 10 m of them in the open. Sabotage: he walks to an enemy battery and wrecks an engine every 5 s beside it, or slips over the wall by a gate and unbars it from inside in 15 s. Attempt: he walks up to an enemy hero or general and strikes once (40 % kills, 30 % wounds, 30 % fails). Once he has acted he fights as a weak light man; three enemy men around him take him.",
		"good_vs": "Batteries left unguarded, a shut gate, an enemy general or hero.",
		"weak_vs": "Any fight once he is seen.",
		"cls": CLS_INF, "mount": MOUNT_FOOT,
		"attack": 30, "defence": 20, "armour": 3, "shield": 0, "mshield": 0,  # a weak light man (light infantry 36 / 26 / 4)
		"damage": 30, "reach": 1024, "mass": 70,
		"walk": 164, "run": 451,  # light infantry's pace
		"hp": 80, "cooldown": 9, "morale": 1000, "nobreak": 1,
		"cost": 800, "str_pct": 0, "upkeep_pct": 0, "char_pct": 0,
		"hidden": 1, "climb": 13,
	},
	{
		"key": "diplomat", "role": "command", "line": "diplomat", "name": "Diplomat", "short": "Diplomat", "icon": 22, "sprite": 0,
		"mel_kind": "char", "mel_street": "single", "mel_front": "none", "fb_kind": "none", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_DIPLOMAT,
		"what": "Agent: diplomat (unarmed)",
		"desc": "An envoy under a white flag. Friendly units within 30 m lose only half the heart they would from fear (beasts, routing friends, artillery). Parley: he walks to within 20 m of a routing enemy unit, or one below a quarter of its morale; for 5 s it stops fighting (the men near it hold), then it surrenders (60 % routing, 35 % wavering) and its men are taken prisoner. A garrison on a wall surrenders only once its plaza is held. He never fights; only missiles can kill him during a parley.",
		"good_vs": "Broken or wavering enemy units: prisoners instead of a pursuit.",
		"weak_vs": "Anything that reaches him: he never strikes back.",
		"cls": CLS_INF, "mount": MOUNT_FOOT,
		"attack": 0, "defence": 15, "armour": 2, "shield": 0, "mshield": 0,
		"damage": 4, "reach": 1024, "mass": 70,
		"walk": 140, "run": 400,
		"hp": 100, "cooldown": 10, "morale": 1000, "nobreak": 1, "unarmed": 1,
		"cost": 800, "str_pct": 0, "upkeep_pct": 0, "char_pct": 0,
		"ch_r": 30 * 1024, "au_steady": 50, "climb": 13,
	},
]


## Field of wagon tier w (0 if out of range); "pace" with h horses alive.
## The West pack's rows (slice 2a, 2026-10-14; "pack": "west"): pike and
## shot of about 1650 for the Caribbean campaign. Appended after every Rome
## row (CHARS) so each Rome index, price and battle hash is unchanged
## (ROME_N: the Rome rows' count). Built like LIGHT_MISSILE (each row its own
## base, "line" its own), with faction variants in WEST_TIERS. Gun numbers
## from the brief's yardsticks (a dense block at 60 m: about 30 % of the
## balls strike; at 100 m about 10 %); the rest copied from the Rome row
## named in each comment. Sprites map onto existing sets (the set field is
## full): West art is a later slice.
const WEST: Array[Dictionary] = [
	{
		"key": "musketeers", "role": "line", "line": "musket", "pack": "west", "name": "Musketeers", "short": "Musket",
		"mel_kind": "shot", "mel_street": "cover_line", "mel_front": "bayonet", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 23, "sprite": 3, "sprite_set": 16,
		"size": 100, "files0": 25,
		"what": "Line infantry with matchlocks",
		"desc": "Matchlock men in a close line. The whole unit fires one volley, then reloads for twelve seconds: a volley at 60 m drops a dozen men of a dense block, and every volley that lands shakes the unit it strikes (horses most of all). Armour and shields are little use against a ball. By default they hold their fire until the enemy is within about 85 m or coming on. Poor in melee even with the plug bayonet: keep pikes beside them against horse and foot that close.",
		"good_vs": "Dense blocks and armoured men in the open, cavalry charging their front (volleys shake horses), anything standing in range.",
		"weak_vs": "Cavalry or swordsmen that reach them, a flank attack, targets behind friends (they need a clear line).",
		"cls": CLS_MISSILE,
		"attack": 22, "defence": 18,  # archers 18 / 16: the musket butt and a short sword
		"armour": 4, "shield": 0, "mshield": 0,  # a buff coat at most
		"damage": 26, "reach": 1126, "mass": 70,
		"walk": 140,        # 1.4 m/s: archers' 1.5 less the musket, rest and bandolier
		"run": 390,         # 3.8 m/s
		"hp": 85, "cooldown": 11,
		"morale": 640,      # archers' 640
		"file_sp": 1126, "rank_sp": 1434,  # a close line, four deep
		"m_gun": 1,
		"m_range": 120 * 1024,  # a matchlock's aimed range (the volley rule holds most fire to 84 m)
		"m_damage": 120,    # a lead ball: a man it strikes is down (a horse about half the time)
		"m_ap": 85,         # armour keeps out little of a ball
		"m_spen": 60,       # nor does a shield
		"m_ammo": 20,       # a bandolier's charges and a pouch of balls
		"m_reload": 120,    # 12 s a volley
		"m_spread": 10, "m_spread0": 512,
		"m_spread2": 135,   # scatter 6 m at 60 m, 15 m at 100 m (an arrow's 4.5 % + 1 m: 5.5 / 5.5 m)
		"m_speed": 20480,   # 200 m/s: a ball arrives at once
		"m_arc": 0, "m_apex": 3,  # flat: a clear line past friends and over the ground
		"m_fear": 60,       # per volley that lands (riders +50 %): stones 60 a shot
		"m_hgain": 50,
		"cost": 6,          # 600 a unit (archers 400)
		"climb": 14,
	},
	{
		"key": "w_pikemen", "role": "line", "line": "pike", "pack": "west", "name": "Pikemen", "short": "Pike",
		"mel_kind": "pike", "mel_street": "line", "mel_front": "pike", "fb_kind": "short_sword", "fb_pct": 40, "edge_pct": 0,  # melee doctrine
		"icon": 3, "sprite": 2, "sprite_set": 17, "copy": "pike",
		"size": 120, "files0": 20,
		"what": "Pike block",
		"desc": "A dense block of 5 m pikes, the musketeers' shield: while formed and facing the enemy no horse or foot gets past the points. A big, slow target for guns; once disordered or flanked they fall back on short swords.",
		"good_vs": "Cavalry and foot attacking its front, guarding musketeers beside it.",
		"weak_vs": "Musket volleys and cannon (a deep block is the best target there is), flank and rear attacks, being made to turn.",
		"cost": 5,
	},
	{
		"key": "buccaneers", "role": "skirmish", "line": "buccaneer", "pack": "west", "name": "Buccaneers", "short": "Buccaneer",
		"mel_kind": "skirm", "mel_street": "loose", "mel_front": "machete", "fb_kind": "same", "fb_pct": 100, "edge_pct": 10,  # melee doctrine
		"icon": 26, "sprite": 4, "sprite_set": 18,
		"size": 60, "files0": 15,
		"what": "Skirmishing marksmen",
		"desc": "Hunters of Hispaniola's wild cattle with long buccaneer muskets: the best shots in the Indies. They fight in loose order, fire further and truer than any line musketeer but reload slowly, and by default fall back from anything that comes for them. Poor in a stand-up melee.",
		"good_vs": "Officers, gun crews, cavalry and any dense target at long range; skirmishers.",
		"weak_vs": "Cavalry that catches them, any melee unit that closes, a long fight.",
		"cls": CLS_MISSILE,
		"attack": 28, "defence": 22,  # javelinmen 28 / 22: cutlass and knife
		"armour": 2, "shield": 0, "mshield": 0,
		"damage": 30, "reach": 1126, "mass": 70,
		"walk": 160, "run": 430,  # javelinmen's 4.2 m/s
		"hp": 85, "cooldown": 10,
		"morale": 680,      # hard men, but no line
		"file_sp": 1843, "rank_sp": 2048,  # javelinmen's loose order
		"skirm": 1,
		"cover": 1,         # hunters: every rock and tree (slice 2b)
		"m_gun": 1,
		"m_range": 140 * 1024,  # a long hunting musket
		"m_damage": 130,    # a heavy hunting ball
		"m_ap": 85, "m_spen": 60,
		"m_ammo": 24,
		"m_reload": 180,    # 18 s: careful loading
		"m_spread": 10, "m_spread0": 512,
		"m_spread2": 100,   # 74 % of the musketeers': 11.5 m at 100 m, 4.7 m at 60 m (balance T: 60, 7.5 m at 100 m, won the open-field firefight against equal-cost line musketeers)
		"m_speed": 20480,
		"m_arc": 0, "m_apex": 3,
		"m_fear": 30,
		"m_hgain": 60,
		"cost": 7,          # 420 a unit
		"climb": 13,
		"pistols": 2,       # roles step 2: a brace in the belt for the boarding (AB_PISTOL)
	},
	{
		"key": "rodeleros", "role": "shock", "line": "heavy", "pack": "west", "name": "Rodeleros", "short": "Rodelero",
		"mel_kind": "sword", "mel_street": "line", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 24, "sprite": 0, "sprite_set": 19,
		"size": 100, "files0": 25,
		"what": "Sword and buckler shock foot",
		"desc": "Spanish sword-and-buckler men in morion and breastplate who duck under the pikes and cut their way into the enemy line. They win most straight fights hand to hand, but their small round shields stop nothing a musket throws.",
		"good_vs": "Musketeers and pikemen locked in melee, light foot, the flanks of a pike block.",
		"weak_vs": "Musket volleys at range, cavalry charging their flank, formed pike fronts head on.",
		"cls": CLS_INF,
		"attack": 42, "defence": 34,  # heavy swords 40 / 35: quick swordsmen
		"armour": 12, "shield": 35, "mshield": 40,  # a breastplate; a buckler (heavy swords' big shield 40 / 70)
		"damage": 40, "reach": 1229, "mass": 85,
		"walk": 140, "run": 400,
		"hp": 100, "cooldown": 10,
		"morale": 860,
		"cost": 6,
		"climb": 15,
	},
	{
		"key": "cutlass", "role": "shock", "line": "heavy", "pack": "west", "name": "Cutlass Men", "short": "Cutlass",
		"mel_kind": "close", "mel_street": "loose", "mel_front": "cutlass", "fb_kind": "same", "fb_pct": 100, "edge_pct": 10, "pistols": 1,  # melee doctrine
		"icon": 25, "sprite": 0, "sprite_set": 20,
		"size": 100, "files0": 25,
		"what": "Boarding-party shock foot",
		"desc": "Pirates with cutlass, axe and pistol in the belt, no armour and no drill: they fire the pistol point-blank as they reach the enemy and rush in screaming, and win or run. Fast and fierce, poor against a steady front and easy meat for volleys.",
		"good_vs": "Musketeers and gun crews they reach, light troops, routers.",
		"weak_vs": "Formed pikes, armoured foot in a long fight, volleys and cavalry in the open.",
		"cls": CLS_INF,
		"attack": 40, "defence": 26,  # light infantry 36 / 26
		"armour": 3, "shield": 10, "mshield": 10,
		"damage": 40, "reach": 1126, "mass": 70,
		"walk": 165, "run": 460,
		"hp": 90, "cooldown": 9,
		"morale": 700,
		"cover": 1,         # no drill: they rush from cover (slice 2b)
		"cost": 5,
		"climb": 13,
	},
	{
		"key": "lancers", "role": "horse_shock", "line": "cav", "pack": "west", "name": "Lancers", "short": "Lancers",
		"mel_kind": "cav_shock", "mel_street": "column", "mel_front": "lance", "fb_kind": "sword", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 27, "sprite": 5, "sprite_set": 21,
		"size": 60, "files0": 15,
		"what": "Light lance cavalry",
		"desc": "Spanish and Mexican lancers on quick horses. A charge at full speed is as deadly as any heavy horse's into a flank, a rear or a battery, and they ride down routers and skirmishers. Little armour: volleys and pikes cost them dearly.",
		"good_vs": "Musketeers and gun crews caught in the open or the flank, skirmishers, routers.",
		"weak_vs": "Pike fronts, musket volleys from the front, a long melee.",
		"cls": CLS_CAV, "mount": MOUNT_HORSE,
		"attack": 36, "defence": 26,  # shock cavalry 36 / 28
		"armour": 6, "shield": 10, "mshield": 10,
		"damage": 34, "reach": 2048, "mass": 380,
		"walk": 220, "run": 860,
		"hp": 140, "cooldown": 10,
		"morale": 740,
		"file_sp": 2048, "rank_sp": 3072,
		"charge": 75,       # shock cavalry 70: the lance at full gallop
		"turn": 18,
		"m_vuln": 120, "m_down": 9,
		"cost": 9,
		"climb": 24,
	},
	{
		"key": "pistoleers", "role": "horse_skirmish", "line": "pistol", "pack": "west", "name": "Pistoleers", "short": "Pistols",
		"mel_kind": "cav_missile", "mel_street": "column", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 28, "sprite": 5, "sprite_set": 22,
		"size": 60, "files0": 15,
		"what": "Pistol cavalry",
		"desc": "Riders with a brace of pistols. Left to themselves they caracole: ride to pistol range, fire both barrels, wheel back out of reach to reload, and come again; a routed or pinned enemy they ride down. Ordered to charge, they fire the brace at about 25 m and crash in after it, then fight with the sword.",
		"good_vs": "Musketeers and crews, cavalry they shoot before contact, the flanks of engaged units.",
		"weak_vs": "Pike fronts, musket volleys from a steady line, heavy cavalry head on.",
		"cls": CLS_CAV, "mount": MOUNT_HORSE,
		"attack": 32, "defence": 28,
		"armour": 8, "shield": 0, "mshield": 0,
		"damage": 30, "reach": 1638, "mass": 400,
		"walk": 215, "run": 820,
		"hp": 150, "cooldown": 10,
		"morale": 740,
		"file_sp": 2048, "rank_sp": 3072,
		"charge": 55,       # shock cavalry 70: the sword, not the lance
		"turn": 16,
		"m_vuln": 120, "m_down": 9,
		"m_gun": 1,
		"m_range": 25 * 1024,  # a wheel-lock pistol: point blank
		"m_damage": 90, "m_ap": 80, "m_spen": 50,
		"m_ammo": 2,        # a brace of pistols
		"m_reload": 40,     # the second pistol from the holster
		"m_spread": 120, "m_spread0": 512,
		"m_speed": 20480, "m_arc": 0, "m_apex": 3,
		"m_fear": 40,
		"cost": 10,         # 600 a unit, shock cavalry's
		"climb": 24,
		"pistols": 2,       # roles step 2: the brace again at contact (AB_PISTOL; the cuirassiers inherit it)
	},
	{
		"key": "native_warriors", "role": "shock", "line": "light", "pack": "west", "name": "Warriors", "short": "Warriors",
		"mel_kind": "close", "mel_street": "loose", "mel_front": "club", "fb_kind": "same", "fb_pct": 100, "edge_pct": 10,  # melee doctrine
		"icon": 32, "sprite": 0, "sprite_set": 23,
		"size": 100, "files0": 25,
		"what": "Fast shock foot",
		"desc": "Maya and Miskito warriors with obsidian-edged clubs, spears and cotton armour: fast through the forest and fierce in a rush, but no match for a volley in the open or a steady pike front.",
		"good_vs": "Musketeers and gunners caught reloading, skirmishers, flanks; any fight in the woods.",
		"weak_vs": "Volleys and cannon in the open, formed pikes, cavalry.",
		"cls": CLS_INF,
		"attack": 38, "defence": 24,  # light infantry 36 / 26
		"armour": 2, "shield": 15, "mshield": 25,
		"damage": 36, "reach": 1229, "mass": 65,
		"walk": 175, "run": 480,  # light infantry 4.4 m/s
		"hp": 85, "cooldown": 9,
		"morale": 620,
		"cost": 4,
		"climb": 11,
		"woods_pct": 60,    # at home in the forest
		"cover": 1,         # ... and fight from it (slice 2b)
	},
	{
		"key": "native_bowmen", "role": "skirmish", "line": "archer", "pack": "west", "name": "Bowmen", "short": "Bowmen",
		"mel_kind": "skirm", "mel_street": "loose", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 33, "sprite": 3, "sprite_set": 24, "copy": "archer",
		"size": 80, "files0": 20,
		"what": "Missile infantry",
		"desc": "Native archers who shoot over friends and through the canopy. Arrows do little against breastplates but tell on unarmoured men and horses; by default they fall back from melee.",
		"good_vs": "Light troops, buccaneers and gun crews, horses in the open.",
		"weak_vs": "Musketeers (who outrange nothing but hit far harder), cavalry, armoured foot.",
		"m_range": 120 * 1024,  # archers 140 m: lighter bows
		"skirm": 1,
		"woods_pct": 60,
		"cover": 1,
		"cost": 4,
	},
	{
		"key": "light_gun", "role": "guns_field", "line": "light_gun", "pack": "west", "name": "Light Guns", "short": "Falconets",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 31, "sprite": 6, "sprite_set": 25, "engine_set": 26,
		"size": 12, "files0": 4,
		"what": "Light artillery (falconets)",
		"desc": "Four small bronze guns on light carriages, three gunners each. A roundshot flies flat and fast and bounds on through the ranks behind, killing a file of men; every shot that lands shakes the unit it strikes. They need a clear line past friends and over the ground, cannot fire on the move and take a while to limber and unlimber. Gunners are poor fighters.",
		"good_vs": "Pike blocks and deep columns shot along their depth, cavalry standing in range, enemy gunners.",
		"weak_vs": "Cavalry and foot that reach them, targets behind friends or a crest.",
		"cls": CLS_ART,
		"attack": 14, "defence": 14, "armour": 3, "shield": 0, "mshield": 0,  # Bolt Throwers' crews
		"damage": 22, "reach": 1024, "mass": 70,
		"walk": 100,        # 1 m/s with the guns hauled (Bolt Throwers 0.8)
		"run": 400,
		"hp": 75, "cooldown": 12, "morale": 450,
		"file_sp": 6 * 1024, "rank_sp": 1229,
		"turn": 3,
		"crew": 3, "crew_min": 2,
		"m_gun": 1,
		"m_kind": 1,
		"m_range": 300 * 1024,
		"m_min": 10 * 1024,
		"m_damage": 230,    # a roundshot's energy (bolt 120): kills through a file of men
		"m_ap": 90,
		"m_ammo": 14, "m_reserve": 14, "m_refill": 60,
		"m_reload": 250,    # 25 s a shot at full crew
		"m_spread": 14, "m_spread0": 400,
		"m_speed": 25600,   # 250 m/s
		"m_arc": 0, "m_apex": 2,
		"m_pierce": 6,
		"m_plough": 30 * 1024,  # the ball bounds on 30 m past the aim point
		"m_fear": 55,       # per shot that lands (bolt 22, stone 60)
		"m_obj": 200,       # gates and towers: twice a bolt
		"arc": 71, "traverse": 3,
		"deploy": 80,       # 8 s to unlimber, 4 s to limber
		"e_hp": 200,
		"cost": 30,         # 360 a unit (Bolt Throwers 400)
		"climb": 35,
		"m_hgain": 60,
	},
	{
		"key": "field_gun", "role": "guns_field", "line": "field_gun", "pack": "west", "name": "Culverins", "short": "Culverins",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 29, "sprite": 6, "sprite_set": 25, "engine_set": 26,
		"size": 12, "files0": 3,
		"what": "Field artillery (culverins)",
		"desc": "Three long iron culverins, four gunners to each: the heaviest guns that take the field. A roundshot carries 450 m and ploughs on through eight men; it breaches gates and walls. Very slow to reload, to move and to set up; gunners are poor fighters.",
		"good_vs": "Pike blocks and columns, batteries, gates and walls, anything standing in its long range.",
		"weak_vs": "Cavalry and foot that reach it, targets behind friends or a crest, a war of movement.",
		"cls": CLS_ART,
		"attack": 14, "defence": 14, "armour": 3, "shield": 0, "mshield": 0,
		"damage": 22, "reach": 1024, "mass": 70,
		"walk": 60,         # 0.6 m/s: oxen and men on the drag ropes
		"run": 400,
		"hp": 75, "cooldown": 12, "morale": 450,
		"file_sp": 9 * 1024, "rank_sp": 1229,
		"turn": 2,
		"crew": 4, "crew_min": 2,
		"m_gun": 1,
		"m_kind": 1,
		"m_range": 450 * 1024,
		"m_min": 15 * 1024,
		"m_damage": 320,
		"m_ap": 95,
		"m_ammo": 12, "m_reserve": 12, "m_refill": 80,
		"m_reload": 400,    # 40 s a shot at full crew
		"m_spread": 12, "m_spread0": 500,
		"m_speed": 30720,   # 300 m/s
		"m_arc": 0, "m_apex": 2,
		"m_pierce": 8,
		"m_plough": 50 * 1024,
		"m_fear": 80,
		"m_obj": 450,       # a gate: 360 a hit (a stone 360, a bolt 80)
		"arc": 57, "traverse": 2,
		"deploy": 180,      # 18 s to set up (stone thrower 12 s)
		"e_hp": 320,
		"cost": 40,         # 480 a unit
		"climb": 50,
		"m_hgain": 80,
	},
]
## The West harbour fort's own guns (slice 2c; docs/DESIGN.md "Forts and
## fighting from buildings"): fixed pieces the sim mounts on the fort's gun
## platforms (its bastions and seaward curtain) for the defending side, as
## Rome's tower engines (SPECIAL). After every other row (the West pack's
## included), so every earlier index is unchanged; not recruited (line
## "siege", cost 0), not in the pickers.
const FORT_ROWS: Array[Dictionary] = [
	{
		"key": "fort_gun", "role": "guns_field", "line": "siege", "pack": "west", "name": "Fort Gun", "short": "Fort Gun",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 30, "sprite": 6, "sprite_set": 25, "engine_set": 26,
		"what": "Fort artillery (the bastions' guns)",
		"desc": "A long iron gun on a garrison carriage behind the fort's parapet, with a crew of four. It sweeps the glacis, the ditch and the town's streets in its line with roundshot that bounds on through the ranks, and batters siege works and guns in reach. It cannot move and turns all the way round. Gone when its crew is shot down or its platform is battered by enemy guns.",
		"good_vs": "Columns crossing the glacis, batteries, rams and ladder parties in its line.",
		"weak_vs": "Men under the walls out of its line, skirmishers picking off its crew.",
		"cls": CLS_ART,
		"fixed": 1,
		"attack": 14, "defence": 16, "armour": 4, "shield": 0, "mshield": 0, "damage": 22,
		"reach": 1024, "mass": 70, "walk": 60, "run": 200, "hp": 80, "cooldown": 12, "morale": 1000,
		"file_sp": 8 * 1024, "rank_sp": 1229, "turn": 0,
		"crew": 4, "crew_min": 2,
		"m_gun": 1, "m_kind": 1,
		"m_range": 260 * 1024, "m_min": 12 * 1024,
		"m_damage": 260, "m_ap": 95,
		"m_ammo": 16, "m_reload": 400,
		"m_spread": 12, "m_spread0": 500,
		"m_speed": 28672, "m_arc": 0, "m_apex": 2,
		"m_pierce": 7, "m_plough": 40 * 1024, "m_fear": 70, "m_obj": 300,
		"arc": 512, "traverse": 3, "deploy": 1, "e_hp": 1500, "cost": 0, "size": 4,
		"m_hgain": 80,
	},
]
## Faction variants of the WEST rows ("of": the row's key), built like
## LIGHT_MISSILE_TIERS (TIER_DELTA, TIER_PRICE of the line, "add", "price_add").
const WEST_TIERS: Array[Dictionary] = [
	{"key": "musketeers2", "role": "line", "of": "musketeers", "tier": 2, "name": "Veteran Musketeers", "short": "Vet Musket",
		"blurb": "Old soldiers of the European wars who load faster and stand their ground.",
		"add": {"m_reload": -20, "m_spread2": -15}, "price_add": -8},  # 117 %: 702 gold, cost 7 a man (the line's 125 % was 750; 2026-11-26)
	{"key": "w_pikemen2", "role": "line", "of": "w_pikemen", "tier": 2, "name": "Veteran Pikemen", "short": "Vet Pike",
		"blurb": "Tercio veterans who keep the hedge of points steady under fire."},  # the pike line's 120 %: 720 gold, upkeep 108 (owner 2026-11-30: "720 to follow Rome's line"; it was 840 by price_add 20 before)
	{"key": "cuirassiers", "role": "horse_skirmish", "of": "pistoleers", "tier": 2, "name": "Cuirassiers", "short": "Cuirassiers",
		"blurb": "Armoured shock horse, not a plain upgrade: pistol riders in three-quarter armour who ride down foot, no better than pistoleers against horse or fire, and dearer.",
		"add": {"armour": 6, "mass": 40, "charge": 10, "run": -30}, "price_add": 10},
]
## West rows added after the fort gun (so every earlier index, the tier rows
## and the fort gun, is unchanged): the heavy guns (owner 2026-10-23: tiers 2
## and 3 of the Workshop are light and heavy guns in the Caribbean).
const WEST_LATE: Array[Dictionary] = [
	{
		"key": "heavy_gun", "role": "guns_siege", "line": "field_gun", "pack": "west", "tier": 2, "name": "Heavy Guns", "short": "24-pdrs",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 29, "sprite": 6, "sprite_set": 25, "engine_set": 26,
		"size": 12, "files0": 3,
		"what": "Siege artillery (24-pounders)",
		"desc": "Three massive 24-pounders, four gunners to each: the guns that open a bastion. A roundshot carries 520 m, ploughs through ten men and splinters gates and walls in a few hits. Slowest of all to reload, to haul and to plant; gunners are poor fighters. A siege gun, not a better field gun: it is for walls and costs far more.",
		"good_vs": "Walls, gates and bastions, batteries, blocks standing in its great range.",
		"weak_vs": "Cavalry and foot that reach it, anything behind friends or a crest, a war of movement.",
		"cls": CLS_ART,
		"attack": 14, "defence": 14, "armour": 3, "shield": 0, "mshield": 0,
		"damage": 22, "reach": 1024, "mass": 70,
		"walk": 40,         # 0.4 m/s: teams of oxen on the drag ropes
		"run": 400,
		"hp": 75, "cooldown": 12, "morale": 450,
		"file_sp": 9 * 1024, "rank_sp": 1229,
		"turn": 2,
		"crew": 4, "crew_min": 2,
		"m_gun": 1,
		"m_kind": 1,
		"m_range": 520 * 1024,
		"m_min": 20 * 1024,
		"m_damage": 420,
		"m_ap": 100,
		"m_ammo": 10, "m_reserve": 10, "m_refill": 80,
		"m_reload": 520,    # 52 s a shot at full crew
		"m_spread": 12, "m_spread0": 500,
		"m_speed": 32768,   # 320 m/s
		"m_arc": 0, "m_apex": 2,
		"m_pierce": 10,
		"m_plough": 60 * 1024,
		"m_fear": 90,
		"m_obj": 700,       # a wall breaker (culverins 450)
		"arc": 57, "traverse": 2,
		"deploy": 240,      # 24 s to set up
		"e_hp": 400,
		"cost": 60,         # 720 a unit
		"climb": 50,
		"m_hgain": 80,
	},
	# ---- The Caribbean roster, batch 1 (owner 2026-10-23; docs/design/battle_sim.md "The Caribbean roster,
	# batch 1"): seven rows after the heavy gun, so every earlier index is unchanged. Sprite sets 27-33
	# (docs/design/art_pipeline.md). The grenade and the shell are AMMO kinds 11 and 12 (aoe bursts).
	{
		"key": "grenadiers", "role": "shock", "line": "grenadier", "pack": "west", "tier": 1, "name": "Grenadiers", "short": "Grenadier",
		"mel_kind": "shot", "mel_street": "cover_line", "mel_front": "hanger", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 24, "sprite": 0, "sprite_set": 27,
		"size": 60, "files0": 15,
		"what": "Siege specialists: grenades break gates and clear walls and houses; weak in the open field",
		"desc": "Siege specialists: grenades break gates and clear walls and houses; weak in the open field. Tall picked men in fur caps who carry iron grenades and a sword. They lob a grenade over their own front into the enemy's ranks or a held house: it bursts 3 m wide, throws men down and shakes the whole unit, and four make a door give way. Four throws and they are swordsmen; stay clear of their own grenades and of any volley.",
		"good_vs": "Pike blocks and dense columns, men holding houses or a gate, anything standing still in range 25 m.",
		"weak_vs": "Musket volleys and cannon before they close, cavalry, being caught reloading with nothing left to throw.",
		"cls": CLS_MISSILE,  # (the sim runs the fire logic of CLS_MISSILE, cavalry and artillery only: a melee-trained man who throws is missile class; with ammo it stands off at 85 % of the range and throws, then closes)
		"attack": 41, "defence": 30,  # between rodeleros 42 / 34 and cutlass men 40 / 26
		"armour": 5, "shield": 0, "mshield": 0,  # a buff coat, no shield: the musket is slung on the back
		"damage": 40, "reach": 1126, "mass": 75,
		"walk": 145, "run": 410,
		"hp": 95, "cooldown": 10,
		"morale": 900,      # rodeleros 860: picked men
		"m_kind": 2,        # lobbed, bursts (the grenade AMMO kind: aoe)
		"m_range": 25 * 1024,
		"m_min": 6 * 1024,  # (artillery's minimum only: foot do not read it yet)
		"m_damage": 150, "m_ap": 0,
		"m_ammo": 4,
		"m_reload": 150,    # 15 s
		"m_spread": 60, "m_spread0": 1024,
		"m_speed": 2560,    # 25 m/s
		"m_arc": 1, "m_lead": 90, "m_long": 50,
		"m_fear": 80,       # a burst among them: culverins 80
		"m_obj": 90,        # was 120 (2026-11-13: siege specialists, the grenade cut a quarter on gates and buildings): a door in a handful of throws (the grenade kind's obj gives about 72 a throw)
		"m_hgain": 100, "m_ak": 11,
		"cost": 11,         # 660 a unit (was 8, 480; owner 2026-11-13: the grenadiers are siege specialists)
		"climb": 14,
	},
	{
		"key": "dragoons", "role": "horse_skirmish", "line": "dragoon", "pack": "west", "tier": 1, "name": "Dragoons", "short": "Dragoons",
		"mel_kind": "cav_missile", "mel_street": "column", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 28, "sprite": 5, "sprite_set": 28,
		"size": 40, "files0": 10,
		"what": "Mounted musketeers",
		"desc": "Foot with horses: they ride to a flank or a ford at a lancer's pace and shoot a musket volley from the saddle's side, a volley every twenty-four seconds and none on the move. Poor in a melee and thin on the ground; a charge into them ends it.",
		"good_vs": "Gun crews and batteries, a flank no foot can reach in time, skirmishers and routers.",
		"weak_vs": "Cavalry, any melee unit that closes, volleys from a steady line.",
		"cls": CLS_CAV, "mount": MOUNT_HORSE,
		"attack": 26, "defence": 24,  # pistoleers 32 / 28
		"armour": 4, "shield": 0, "mshield": 0,
		"damage": 28, "reach": 1228, "mass": 360,
		"walk": 220, "run": 860,  # lancers'
		"hp": 130, "cooldown": 10,
		"morale": 660,
		"file_sp": 2048, "rank_sp": 3072,
		"charge": 25,       # pistoleers 55: a horse to get there, not a charge
		"turn": 18,
		"m_vuln": 120, "m_down": 9,
		"m_gun": 1,
		"m_range": 120 * 1024,
		"m_damage": 120, "m_ap": 85, "m_spen": 60,
		"m_ammo": 20,       # the musketeers'
		"m_reload": 240,    # 24 s: twice the musketeers' 12
		"m_spread": 10, "m_spread0": 512, "m_spread2": 135,
		"m_speed": 20480, "m_arc": 0, "m_apex": 3,
		"m_fear": 60,
		"m_hgain": 50,
		"cost": 10,         # 400 a unit (pistoleers' 10 a man, 60 men)
		"climb": 24,
		"pistols": 2,       # roles step 2: saddle pistols at contact (AB_PISTOL)
	},
	{
		"key": "coureurs", "role": "skirmish", "line": "buccaneer", "pack": "west", "tier": 2, "name": "Coureurs des Bois", "short": "Coureurs",
		"mel_kind": "skirm", "mel_street": "loose", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 10,  # melee doctrine
		"icon": 26, "sprite": 4, "sprite_set": 29,
		"size": 60, "files0": 15,  # buccaneers' 60 men (2026-11-26: tier 2 is better than the tier 1 it follows)
		"what": "Woodsmen marksmen",
		"desc": "French trappers and Indian-trained runners in fringed hide, with a long musket and a knife. They go through trees and scrub nearly as if it were open ground, fire from every rock and trunk, and are gone before a line can turn. Few rounds, little taste for a stand-up fight.",
		"good_vs": "Flanks reached through the woods, gun crews and officers, anything that cannot follow them into the trees.",
		"weak_vs": "Cavalry in the open, any melee unit that closes, a long fight (two rounds fewer than buccaneers).",
		"cls": CLS_MISSILE,
		"attack": 28, "defence": 22,
		"armour": 2, "shield": 0, "mshield": 0,
		"damage": 30, "reach": 1126, "mass": 70,
		"walk": 160, "run": 430,
		"hp": 85, "cooldown": 10,
		"morale": 680,      # as buccaneers
		"file_sp": 1843, "rank_sp": 2048,
		"skirm": 1,
		"cover": 1,
		"woods_pct": 45,    # native warriors and bowmen 60: the best in the table
		"m_gun": 1,
		"m_range": 140 * 1024,
		"m_damage": 130,
		"m_ap": 85, "m_spen": 60,
		"m_ammo": 22,       # buccaneers 24
		"m_reload": 150,    # 15 s (buccaneers 18 s): the faster hand that makes them the better unit
		"m_spread": 10, "m_spread0": 512, "m_spread2": 100,  # the buccaneers' accuracy
		"m_speed": 20480,
		"m_arc": 0, "m_apex": 3,
		"m_fear": 30,
		"m_hgain": 60,
		"cost": 8,          # 480 a unit: 60 men at 8 (buccaneers 7 x 60 = 420)
		"climb": 13,
		"pistols": 2,       # roles step 2: a brace for the close work (AB_PISTOL)
	},
	{
		"key": "boarding_grenadiers", "role": "shock", "line": "heavy", "pack": "west", "tier": 2, "name": "Boarding Grenadiers", "short": "Boarders",
		"mel_kind": "close", "mel_street": "loose", "mel_front": "cutlass", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 25, "sprite": 0, "sprite_set": 30,
		"size": 60, "files0": 15,
		"what": "Cutlass men with grenades",
		"desc": "The Brethren's door-openers: cutlass men with a pair of grenades each, thrown at a gate or a packed deck before the rush. They burst 3 m wide and shake the whole unit they land among; after the second throw they are cutlass men, unarmoured and fierce, and brittle under fire. A specialist, not a better cutlass man: they open a gate or a pike block and lose a plain melee.",
		"good_vs": "A shut gate, men packed behind a barricade or on a deck, musketeers and gun crews they reach.",
		"weak_vs": "Formed pikes, volleys and cannon on the approach, cavalry in the open.",
		"cls": CLS_MISSILE,  # (as the grenadiers)
		"attack": 40, "defence": 26,
		"armour": 3, "shield": 10, "mshield": 10,
		"damage": 40, "reach": 1126, "mass": 70,
		"walk": 165, "run": 460,
		"hp": 90, "cooldown": 9,
		"morale": 700,
		"cover": 1,
		"m_kind": 2,
		"m_range": 15 * 1024,
		"m_min": 3 * 1024,
		"m_damage": 150, "m_ap": 0,
		"m_ammo": 2,        # two grenades each
		"m_reload": 120,
		"m_spread": 60, "m_spread0": 1024,
		"m_speed": 2560,
		"m_arc": 1, "m_lead": 90, "m_long": 50,
		"m_fear": 80,
		"m_obj": 120,
		"m_hgain": 100, "m_ak": 11,
		"cost": 7,          # 420 a unit: cutlass men 5 x 1.3
		"climb": 13,
	},
	{
		"key": "canoe_raiders", "role": "skirmish", "line": "canoe", "pack": "west", "tier": 2, "name": "Canoe Raiders", "short": "Raiders",
		"mel_kind": "close", "mel_street": "loose", "mel_front": "club", "fb_kind": "same", "fb_pct": 100, "edge_pct": 10,  # melee doctrine
		"icon": 32, "sprite": 4, "sprite_set": 31,
		"size": 60, "files0": 15,
		"what": "Amphibious javelin raiders",
		"desc": "Miskito paddlers with javelins and a club, quick as deer and at home in the shallows. On the campaign map a war party of nothing but raiders paddles the coast at a walk and lands anywhere, but a warship that sights it sinks it. On the field they are close fighters in loose order: they throw on the way in and close with the club.",
		"good_vs": "Gun crews and musketeers caught reloading, skirmishers, flanks reached through the woods.",
		"weak_vs": "Volleys and cannon in the open, cavalry, a sustained melee.",
		"cls": CLS_MISSILE,  # (as the javelinmen)
		"attack": 38, "defence": 24,
		"armour": 2, "shield": 10, "mshield": 20,
		"damage": 34, "reach": 1229, "mass": 65,
		"walk": 185, "run": 500,  # native warriors 175 / 480
		"hp": 85, "cooldown": 9,
		"morale": 620,
		"file_sp": 1843, "rank_sp": 2048,
		"cover": 1,
		"woods_pct": 60,
		"amphib": 1,
		# the Rome javelinmen's javelin
		"m_range": 40 * 1024, "m_damage": 42, "m_ap": 60, "m_ammo": 6, "m_spen": 15, "m_reload": 28,
		"m_spread": 40, "m_spread0": 717, "m_speed": 2253, "m_arc": 0, "m_apex": 10, "m_hgain": 100, "m_ak": 1,
		"cost": 4,          # 240 a unit, native warriors' price a man
		"climb": 11,
	},
	{
		"key": "holcan", "role": "shock", "line": "heavy", "pack": "west", "tier": 2, "name": "Holcan Warriors", "short": "Holcan",
		"mel_kind": "close", "mel_street": "line", "mel_front": "club", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 32, "sprite": 0, "sprite_set": 32,
		"size": 60, "files0": 15,
		"what": "Shock foot",
		"desc": "The Itza's war-chiefs' picked men: quilted cotton, a tall fan of feathers and the great obsidian-edged macuahuitl swung in both hands. They hit a line harder than any other foot in the Indies and the sight of the charge shakes the men it falls on, but they wear no armour and give way to a volley and to horse. The Itza's elite shock unit: sixty men, not a stronger war band; a war band's hundred outlast them in a long fight.",
		"good_vs": "A line or a flank in melee, men already shaken, musketeers and gun crews they reach.",
		"weak_vs": "Volleys and cannon on the way in, pike fronts, cavalry.",
		"cls": CLS_INF,
		"attack": 46, "defence": 26,  # rodeleros 42 / 34: all edge, no shield
		"armour": 0, "shield": 0, "mshield": 0,
		"damage": 46, "reach": 1331, "mass": 75,
		"walk": 160, "run": 450,
		"hp": 100, "cooldown": 10,
		"morale": 900,
		# (No charge-fear stat for foot: fear_r / fear_foot is a standing aura and "charge" is the horse's impact,
		# so the holcan's shock is its attack and damage alone.)
		"cost": 6,          # 360 a unit: rodeleros
		"climb": 13,
	},
	{
		"key": "mortar", "role": "guns_siege", "line": "mortar", "pack": "west", "tier": 1, "name": "Mortars", "short": "Mortars",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 29, "sprite": 6, "sprite_set": 25, "engine_set": 33,
		"size": 12, "files0": 3,
		"what": "Siege artillery (mortars)",
		"desc": "Three squat iron mortars, four gunners to each. A hollow shell climbs high over walls, houses and friends and bursts 4 m wide where it lands: it kills a knot of men, wrecks what they hide behind and breaks a gate or a wall in a few hits. Hopeless against anything that moves; the shortest range of 60 m, a minute to reload, the slowest to haul.",
		"good_vs": "Forts, walls, bastions and held houses, packed blocks and batteries standing still.",
		"weak_vs": "Anything that moves, cavalry and foot that reach it, being counter-battered.",
		"cls": CLS_ART,
		"attack": 14, "defence": 14, "armour": 3, "shield": 0, "mshield": 0,
		"damage": 22, "reach": 1024, "mass": 70,
		"walk": 40,
		"run": 400,
		"hp": 75, "cooldown": 12, "morale": 450,
		"file_sp": 8 * 1024, "rank_sp": 1229,
		"turn": 2,
		"crew": 4, "crew_min": 2,
		"m_kind": 2,
		"m_range": 300 * 1024,
		"m_min": 60 * 1024,
		"m_damage": 200, "m_ap": 0,  # moderate: a third of that at the edge of the burst
		"m_ammo": 8, "m_reserve": 8, "m_refill": 80,
		"m_reload": 600,    # 60 s a shell at full crew
		"m_spread": 60, "m_spread0": 2048,  # wide: poor against anything moving (stone thrower 48 / 1536)
		"m_speed": 3072,    # 30 m/s: a 10 s flight at 300 m
		"m_arc": 1, "m_lead": 90, "m_long": 50,
		"m_pierce": 6,
		"m_fear": 90,
		"m_obj": 500,       # against walls and gates (the destruction build reads it)
		"arc": 57, "traverse": 2,
		"deploy": 240,
		"e_hp": 320,
		"cost": 50,         # 600 a unit
		"climb": 50,
		"m_hgain": 150, "m_ak": 12,
	},
	# ---- The Caribbean roster, batch 2 (owner 2026-10-24; docs/design/battle_sim.md "The Caribbean roster, batch 2"):
	# seven rows after the mortar, so every earlier index is unchanged. Sprite sets 34-40 (engine set 36 for the naval
	# gun). Four new lines (marine, naval_gun, militia, maroon); the rest sit in existing lines (dragoon, javelin, sling).
	{
		"key": "mounted_arquebusiers", "role": "horse_skirmish", "line": "dragoon", "pack": "west", "tier": 1, "name": "Mounted Arquebusiers", "short": "Arquebus",
		"mel_kind": "cav_missile", "mel_street": "column", "mel_front": "sword", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 28, "sprite": 5, "sprite_set": 34,
		"size": 40, "files0": 10,
		"what": "Spanish horse shot",
		"desc": "Spain's answer to the open field: gentlemen-troopers in morion and buff coat with an arquebus across the saddle and a brace of pistols. They ride to a flank, loose a volley, wheel out of reach and come again, and shoot a party in the open out of the cover it was counting on; at close quarters the pistols and a sword, better than a dragoon's, worse than a lancer's.",
		"good_vs": "Native parties and skirmishers caught in the open, gun crews and batteries, a flank no foot can cover, routers.",
		"weak_vs": "Lancers and cavalry that close, volleys from a steady line, anything in the trees where a horse cannot go.",
		"cls": CLS_CAV, "mount": MOUNT_HORSE,
		"attack": 28, "defence": 25,  # dragoons 26 / 24, lancers 36 / 26
		"armour": 5, "shield": 0, "mshield": 0,  # a buff coat and a morion (dragoons 4, lancers 6)
		"damage": 30, "reach": 1331, "mass": 370,
		"walk": 220, "run": 860,  # lancers'
		"hp": 135, "cooldown": 10,
		"morale": 680,      # dragoons 660, lancers 740
		"file_sp": 2048, "rank_sp": 3072,
		"charge": 30,       # dragoons 25, pistoleers 55
		"turn": 18,
		"m_vuln": 120, "m_down": 9,
		"m_gun": 1,
		"m_range": 120 * 1024,  # the dragoons' musket
		"m_damage": 120, "m_ap": 85, "m_spen": 60,
		"m_ammo": 20,
		"m_reload": 240,    # the dragoons': twice the musketeers'
		"m_spread": 10, "m_spread0": 512, "m_spread2": 135,
		"m_speed": 20480, "m_arc": 0, "m_apex": 3,
		"m_fear": 60,
		"m_hgain": 50,
		"cost": 11,         # 440 a unit: dragoons 10 + a tenth
		"climb": 24,
		"pistols": 2,       # the dragoons' brace (AB_PISTOL); the caracole follows from role + firearm (AB_CARACOLE)
	},
	{
		"key": "marines", "role": "line", "line": "marine", "pack": "west", "tier": 1, "name": "Marines", "short": "Marines",
		"mel_kind": "shot", "mel_street": "cover_line", "mel_front": "cutlass", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 23, "sprite": 3, "sprite_set": 35,
		"size": 80, "files0": 20,
		"what": "Naval infantry",
		"desc": "Sea soldiers in short coats and tarred hats, disciplined shot who learned their trade on a deck: a musketeer's volley, a firmer stand and a cutlass that does more than a musket butt. A landing party that holds a beach or a quay, and the nations' answer to pirate boarders; fewer rounds in the pouch than a line regiment.",
		"good_vs": "Boarders and shock foot that reach them, a beach or a quay to hold, anything standing in musket range.",
		"weak_vs": "Cavalry and swordsmen that outflank them, cannon, a long fight (sixteen rounds).",
		"cls": CLS_MISSILE,
		"attack": 28, "defence": 22,  # musketeers 22 / 18, plus a quarter
		"armour": 5, "shield": 0, "mshield": 0,
		"damage": 32, "reach": 1126, "mass": 72,  # musketeers 26
		"walk": 140, "run": 390,
		"hp": 90, "cooldown": 10,
		"morale": 740,      # musketeers 640: a step above
		"file_sp": 1126, "rank_sp": 1434,
		"m_gun": 1,
		"m_range": 120 * 1024,
		"m_damage": 120, "m_ap": 85, "m_spen": 60,
		"m_ammo": 16,       # musketeers 20
		"m_reload": 120,    # the musketeers'
		"m_spread": 10, "m_spread0": 512, "m_spread2": 135,
		"m_speed": 20480, "m_arc": 0, "m_apex": 3,
		"m_fear": 60,
		"m_hgain": 50,
		"cost": 7,          # 560 a unit: between the musketeers (6 a man, 600) and the grenadiers (8, 480)
		"climb": 14,
	},
	{
		"key": "naval_gun", "role": "guns_field", "line": "naval_gun", "pack": "west", "tier": 1, "name": "Landed Naval Guns", "short": "Ship's Guns",
		"mel_kind": "crew", "mel_street": "crew", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 29, "sprite": 6, "sprite_set": 25, "engine_set": 36,
		"size": 12, "files0": 3,
		"what": "Landed ship's guns",
		"desc": "Three demi-cannon unshipped from their decks and lashed on sledges, four seamen to each. A roundshot as heavy as the 24-pounders' carries as far as a culverin's, and splinters a gate or a wall in a few hits; but the sledges are hauled by hand at half the culverins' pace and the sailors reload slowly. The pirates' siege answer, and the Dutch company's.",
		"good_vs": "Gates, walls and bastions in reach of the shore, packed blocks and batteries standing still.",
		"weak_vs": "Cavalry and foot that reach it, anything that moves, being counter-battered.",
		"cls": CLS_ART,
		"attack": 14, "defence": 14, "armour": 3, "shield": 0, "mshield": 0,
		"damage": 22, "reach": 1024, "mass": 70,
		"walk": 30,         # half the culverins' 60
		"run": 400,
		"hp": 75, "cooldown": 12, "morale": 450,
		"file_sp": 9 * 1024, "rank_sp": 1229,
		"turn": 2,
		"crew": 4, "crew_min": 2,
		"m_gun": 1,
		"m_kind": 1,
		"m_range": 450 * 1024,  # the culverins'
		"m_min": 15 * 1024,
		"m_damage": 400,    # the heavy guns' 420, a little under
		"m_ap": 100,
		"m_ammo": 8, "m_reserve": 8, "m_refill": 80,  # what the boats carried
		"m_reload": 480,    # 48 s: culverins 40, heavy guns 52
		"m_spread": 12, "m_spread0": 500,
		"m_speed": 30720,
		"m_arc": 0, "m_apex": 2,
		"m_pierce": 9,
		"m_plough": 55 * 1024,
		"m_fear": 85,
		"m_obj": 550,       # 440 a hit: past the destruction AI's wall-breaker line of 400 (heavy guns 700)
		"arc": 57, "traverse": 2,
		"deploy": 200,      # 20 s to plant (culverins 18, heavy guns 24)
		"e_hp": 360,
		"cost": 50,         # 600 a unit: heavy guns 720, culverins 480
		"climb": 50,
		"m_hgain": 80,
	},
	{
		"key": "colonial_militia", "role": "line", "line": "militia", "pack": "west", "tier": 1, "name": "Colonial Militia", "short": "Militia",
		"mel_kind": "shot", "mel_street": "cover_line", "mel_front": "clubbed_musket", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 23, "sprite": 3, "sprite_set": 37,
		"size": 140, "files0": 28,
		"what": "Town militia",
		"desc": "Planters, clerks and shopkeepers with an old fowling piece apiece, called out when the alarm bell rings. A great many men for the price, who load slowly and shoot wide: they hold a wall and a gate well enough, but in the open they fire one volley and run.",
		"good_vs": "A wall or a gate to hold, raiders landing in numbers, anything that does not close at once.",
		"weak_vs": "Swordsmen, cavalry and any volley returned: they have no armour and little nerve.",
		"cls": CLS_MISSILE,
		"attack": 16, "defence": 14,  # musketeers 22 / 18
		"armour": 0, "shield": 0, "mshield": 0,
		"damage": 22, "reach": 1126, "mass": 68,
		"walk": 140, "run": 380,
		"hp": 75, "cooldown": 12,
		"morale": 380,      # musketeers 640
		"file_sp": 1126, "rank_sp": 1434,
		"m_gun": 1,
		"m_range": 100 * 1024,  # fowling pieces: musketeers 120
		"m_damage": 110, "m_ap": 85, "m_spen": 60,
		"m_ammo": 12,
		"m_reload": 180,    # 18 s: musketeers 12
		"m_spread": 10, "m_spread0": 512, "m_spread2": 175,  # musketeers 135
		"m_speed": 20480, "m_arc": 0, "m_apex": 3,
		"m_fear": 50,
		"m_hgain": 50,
		"cost": 3,          # 420 a unit: musketeers 600
		"upkeep_pct": 70,   # 294 a turn at the rate: 49 % of the musketeers' 600 x 100 %
		"climb": 14,
	},
	{
		"key": "maroons", "role": "skirmish", "line": "maroon", "pack": "west", "tier": 1, "name": "Maroons", "short": "Maroons",
		"mel_kind": "skirm", "mel_street": "loose", "mel_front": "machete", "fb_kind": "same", "fb_pct": 100, "edge_pct": 10,  # melee doctrine
		"icon": 26, "sprite": 4, "sprite_set": 38,
		"size": 60, "files0": 15,
		"what": "Free-community woodsmen",
		"desc": "Men and women of the escaped communities of the hills, with machetes and a few good muskets. They know every trail, move through scrub and forest nearly as if it were open ground, lie in ambush and come out of the trees with the machete: the best fighters of any skirmishers, and useless in a line in the open.",
		"good_vs": "Columns and flanks reached through the woods, gun crews and officers, any skirmisher.",
		"weak_vs": "Cavalry in the open, a long fight at range (ten rounds, a short musket), volleys from a steady line.",
		"cls": CLS_MISSILE,
		"attack": 38, "defence": 24,  # cutlass men 40 / 26, buccaneers 28 / 22
		"armour": 0, "shield": 0, "mshield": 0,
		"damage": 38, "reach": 1126, "mass": 68,
		"walk": 160, "run": 440,
		"hp": 90, "cooldown": 9,
		"morale": 660,      # the cover trait's bonus lifts it in woods
		"file_sp": 1843, "rank_sp": 2048,
		"skirm": 1,
		"cover": 1,
		"woods_pct": 45,    # the coureurs' woods pace
		"m_gun": 1,
		"m_range": 84 * 1024,  # 60 % of the buccaneers' 140 m
		"m_damage": 130,
		"m_ap": 85, "m_spen": 60,
		"m_ammo": 10,
		"m_reload": 200,
		"m_spread": 10, "m_spread0": 512, "m_spread2": 100,  # the buccaneers' accuracy
		"m_speed": 20480,
		"m_arc": 0, "m_apex": 3,
		"m_fear": 30,
		"m_hgain": 60,
		"cost": 5,          # 300 a unit: cutlass men's price a man
		"climb": 13,
	},
	{
		"key": "atlatl", "role": "skirmish", "line": "javelin", "pack": "west", "tier": 1, "name": "Atlatl Dart Throwers", "short": "Atlatl",
		"mel_kind": "skirm", "mel_street": "loose", "mel_front": "club", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 32, "sprite": 4, "sprite_set": 39,
		"size": 60, "files0": 15,
		"what": "Dart throwers",
		"desc": "Itza hunters who hurl feathered darts from a notched throwing-board. A dart carries further than a javelin, comes faster and slips through quilted cloth and light armour; eight to a man and thrown quickly. They shoot from the tree line at a column's flank and fall back into the trees.",
		"good_vs": "Lightly armoured men, gun crews and flanks of a column, anything that cannot follow into the trees.",
		"weak_vs": "Volleys in the open, cavalry, a sustained melee.",
		"cls": CLS_MISSILE,
		"attack": 32, "defence": 22,  # native warriors 38 / 24: a step down
		"armour": 1, "shield": 5, "mshield": 10,
		"damage": 30, "reach": 1126, "mass": 62,  # warriors 36
		"walk": 175, "run": 470,
		"hp": 80, "cooldown": 9,
		"morale": 600,      # warriors 620
		"file_sp": 1843, "rank_sp": 2048,
		"cover": 1,
		"woods_pct": 60,
		"m_range": 45 * 1024,  # javelins 40 m
		"m_damage": 40, "m_ap": 80, "m_ammo": 8, "m_spen": 20, "m_reload": 24,  # javelin: 42, ap 60, 6, 15, 28
		"m_spread": 40, "m_spread0": 717, "m_speed": 2560, "m_arc": 0, "m_apex": 10, "m_hgain": 100, "m_ak": 1,
		"cost": 4,          # 240 a unit: the native warriors' price a man
		"climb": 11,
	},
	{
		"key": "w_slingers", "role": "skirmish", "line": "sling", "pack": "west", "tier": 1, "name": "Slingers", "short": "Slingers",
		"mel_kind": "skirm", "mel_street": "loose", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 14, "sprite": 3, "sprite_set": 40,
		"size": 70, "files0": 14,
		"what": "Missile infantry",
		"desc": "Native youths with plaited slings and a bag of river stones. A stone hurts the unarmoured and the stinging volley makes a Spanish column halt and deploy; they are gone into the trees before it has finished. Weak in melee, and the cheapest men in the Indies.",
		"good_vs": "Unarmoured men, columns on the march, skirmishers and gun crews.",
		"weak_vs": "Armoured and big-shielded foot, cavalry, any melee unit that closes.",
		"cls": CLS_MISSILE,
		"attack": 18, "defence": 16,
		"armour": 2, "shield": 0, "mshield": 0,
		"damage": 22, "reach": 1024, "mass": 65,
		"walk": 160, "run": 430,
		"hp": 75, "cooldown": 11,
		"morale": 560,
		"file_sp": 1638, "rank_sp": 1843,
		"m_range": 80 * 1024,  # Rome's slingers 150 m: a column must close to musket range to answer
		"m_damage": 28, "m_ap": 0,
		"m_ammo": 40, "m_reload": 30,
		"m_spread": 50, "m_spread0": 1024,
		"m_speed": 4096, "m_arc": 1,
		"skirm": 1,
		"cover": 1,
		"woods_pct": 60,
		"m_fear": 20,       # a stone's morale bite
		"m_hgain": 150, "m_ak": 9,
		"cost": 3,          # 210 a unit: the cheapest West row (Rome's slingers 4 a man, 320)
		"climb": 13,
	},
	# ---- The Caribbean roster, batch 3, the characters (docs/design/battle_sim.md "The Caribbean roster,
	# batch 3"): four West character rows after the militia, so every earlier index is unchanged. One man
	# each, on the heroes' and agents' machinery (char_kind = the Rome kind they play as), sprite sets 41-44,
	# a view-only "glyph" (game/ui_icons.gd) for the marker and the card. The numbers are the Champion's,
	# the assassin's and the diplomat's with the batch's fields (au_roles, au_fear, parley_vs, sea_cq).
	{
		"key": "sea_captain", "role": "command", "line": "sea_captain", "pack": "west", "tier": 1, "name": "Sea Captain", "short": "Sea Captain",
		"mel_kind": "char", "mel_street": "single", "mel_front": "cutlass", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 35, "sprite": 0, "sprite_set": 41, "glyph": "hat",
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_FOOT,
		"what": "Hero: sea captain on foot",
		"desc": "A captain who has led boarders over a rail. Friendly skirmishers, shock troops and marines within 40 m strike truer (+15 % to-hit) and stand longer (+3 morale a second); pikemen and musket lines take nothing from him. He fights with a cutlass and a brace of pistols, never breaks, and is cut down only by a crowd or a lucky shot; if he falls, his side near him (60 m) is shaken and the enemy heartened. On the campaign a fleet that carries his army sails with its captain's quality one step higher. Keep him behind the boarders.",
		"good_vs": "Landing parties and boarders: cutlass men, buccaneers, marines and skirmishers; a duel with any single man.",
		"weak_vs": "Being surrounded, missiles, a charge; useless to a pike block or a musket line.",
		"cls": CLS_INF, "mount": MOUNT_FOOT,
		"attack": 46, "defence": 40,  # the Champion's body: Agema's 46 / 40
		"armour": 10, "shield": 0, "mshield": 0,  # a sea coat and a buff jerkin, no shield (the Champion's 16 / 40)
		"damage": 44, "reach": 1331, "mass": 100,
		"walk": 164, "run": 451,
		"hp": 600, "cooldown": 9, "morale": 1000, "nobreak": 1,
		"pistols": 2,       # the brace at contact (AB_PISTOL)
		"cost": 1500, "str_pct": 0, "upkeep_pct": 0, "char_pct": 6,
		"ch_r": 40 * 1024,
		"au_hit": 15, "au_mor": 3, "au_roles": ["skirmish", "shock", "marines"],
		"sea_cq": 1,        # a fleet carrying him sails a captain's tier higher (CCaptain.fleet_tier)
		"fall_r": 60 * 1024, "fall_loss": 120, "fall_gain": 60,
		"duel": 35,
		"climb": 13,
	},
	{
		"key": "privateer", "role": "command", "line": "privateer", "pack": "west", "tier": 1, "name": "Privateer", "short": "Privateer",
		"mel_kind": "char", "mel_street": "single", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 36, "sprite": 0, "sprite_set": 42, "glyph": "knife",
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_ASSASSIN,
		"what": "Agent: privateer (hidden)",
		"desc": "A single man in a dark coat the enemy does not see until he acts or comes within 10 m of them in the open. Sabotage: he walks to an enemy battery and spikes a gun every 5 s beside it, or slips over the wall by a gate and unbars it from inside in 15 s for the boarders. Attempt: he walks up to an enemy hero or general and strikes once (40 % kills, 30 % wounds, 30 % fails). Once he has acted he fights as a weak light man; three enemy men around him take him.",
		"good_vs": "Batteries left unguarded, a shut gate, an enemy general or hero.",
		"weak_vs": "Any fight once he is seen.",
		"cls": CLS_INF, "mount": MOUNT_FOOT,
		"attack": 30, "defence": 20, "armour": 3, "shield": 0, "mshield": 0,
		"damage": 30, "reach": 1024, "mass": 70,
		"walk": 164, "run": 451,
		"hp": 80, "cooldown": 9, "morale": 1000, "nobreak": 1,
		"cost": 800, "str_pct": 0, "upkeep_pct": 0, "char_pct": 0,
		"hidden": 1, "climb": 13,
	},
	{
		"key": "missionary", "role": "command", "line": "missionary", "pack": "west", "tier": 1, "name": "Missionary", "short": "Missionary",
		"mel_kind": "char", "mel_street": "single", "mel_front": "none", "fb_kind": "none", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 37, "sprite": 0, "sprite_set": 43, "glyph": "cross",
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_DIPLOMAT,
		"what": "Agent: missionary (unarmed)",
		"desc": "A friar with a cross held high. Friendly units within 30 m lose only half the heart they would from fear (beasts, routing friends, artillery). Parley: he walks to within 20 m of a routing enemy unit, or one below a quarter of its morale; for 5 s it stops fighting (the men near it hold), then it surrenders and its men are taken prisoner. A garrison on a wall surrenders only once its plaza is held. Against native warriors, bowmen, raiders, holcan, atlatl throwers and slingers he is 25 points more persuasive (85 % routing, 60 % wavering instead of 60 / 35). He never fights; only missiles can kill him during a parley.",
		"good_vs": "Broken or wavering native units: converts and prisoners instead of a pursuit.",
		"weak_vs": "Anything that reaches him: he never strikes back.",
		"cls": CLS_INF, "mount": MOUNT_FOOT,
		"attack": 0, "defence": 15, "armour": 2, "shield": 0, "mshield": 0,
		"damage": 4, "reach": 1024, "mass": 70,
		"walk": 140, "run": 400,
		"hp": 100, "cooldown": 10, "morale": 1000, "nobreak": 1, "unarmed": 1,
		"cost": 800, "str_pct": 0, "upkeep_pct": 0, "char_pct": 0,
		"ch_r": 30 * 1024, "au_steady": 50, "climb": 13,
		"parley_vs": ["native_warriors", "native_bowmen", "canoe_raiders", "holcan", "atlatl", "w_slingers"], "parley_bonus": 25,
	},
	{
		"key": "shaman", "role": "command", "line": "shaman", "pack": "west", "tier": 1, "name": "Shaman", "short": "Shaman",
		"mel_kind": "char", "mel_street": "single", "mel_front": "staff", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 38, "sprite": 0, "sprite_set": 44, "glyph": "feathers",
		"size": 1, "files0": 1, "char": 1, "char_kind": CK_FOOT,
		"what": "Hero: shaman (Ah Kin, Sukia)",
		"desc": "The Itza call him Ah Kin, the Miskito Sukia: a painted priest in a fan of feathers, rattling a staff. Friendly skirmishers and shock troops within 40 m strike truer (+15 % to-hit) and stand longer (+3 morale a second). Enemy units within 30 m of him lose heart as if before beasts (1 a second more, halved by a diplomat's or missionary's steadying). A weak body: he never breaks but falls to a few blows; if he falls, his side near him (60 m) is shaken and the enemy heartened. Keep him in the trees behind the war party.",
		"good_vs": "Standing a war party and frightening the tercio that comes at it.",
		"weak_vs": "Any man who reaches him, missiles, a charge.",
		"cls": CLS_INF, "mount": MOUNT_FOOT,
		"attack": 30, "defence": 25, "armour": 0, "shield": 0, "mshield": 0,
		"damage": 30, "reach": 1126, "mass": 70,
		"walk": 164, "run": 451,
		"hp": 300, "cooldown": 9, "morale": 1000, "nobreak": 1,
		"cost": 1200, "str_pct": 0, "upkeep_pct": 0, "char_pct": 4,
		"ch_r": 40 * 1024,
		"au_hit": 15, "au_mor": 3, "au_roles": ["skirmish", "shock"],
		"au_fear": 1, "au_fear_r": 30 * 1024,
		"fall_r": 60 * 1024, "fall_loss": 120, "fall_gain": 60,
		"climb": 13,
	},
	# ---- Native siege (2026-10-29; docs/design/campaign_rules.md "Native siege, and the natives' buildings"): the
	# Miskito's torch raiders, after every earlier row (every earlier index unchanged). Light shock foot: axes to
	# batter a gate or a palisade stretch (the batter ability's melee form, "batter": m_obj 120 a blow at a gate, 2 / 3
	# of it at a palisade stretch, nothing at stone) and two fire pots a man (the grenade ability with the fire
	# pots kind, AMMO 7: a held house or a shut gate within 20 m set alight).
	{
		"key": "torch_raiders", "role": "shock", "line": "siege", "pack": "west", "tier": 1, "name": "Torch Raiders", "short": "Torches",
		"mel_kind": "close", "mel_street": "loose", "mel_front": "axe", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 32, "sprite": 0, "sprite_set": 45,
		"size": 60, "files0": 15,
		"what": "Gate breakers with axes and fire pots",
		"desc": "Miskito raiders with stone and trade-iron axes, a torch and two clay pots of burning pitch each. Sent at a gate or a stretch of palisade they hack at it until it gives (a stone wall they cannot hurt); a pot thrown at a held house or a shut gate sets it alight. Poor in an open fight: no armour, and less skill with the axe than the warriors.",
		"good_vs": "Wooden gates and palisades, men holding timber houses, a gate with nobody on it.",
		"weak_vs": "Any formed foot or horse in the open, volleys on the way in, stone walls.",
		"cls": CLS_MISSILE,  # (as the grenadiers: the sim runs the throw for missile class only; they close to melee once the pots are gone)
		"attack": 34, "defence": 20,  # native warriors 38 / 24
		"armour": 0, "shield": 0, "mshield": 0,
		"damage": 32, "reach": 1126, "mass": 65,
		"walk": 175, "run": 480,  # native warriors'
		"hp": 85, "cooldown": 9,
		"morale": 600,
		"cover": 1,
		"woods_pct": 60,
		"m_kind": 2,        # lobbed (the fire pots kind: fire 70, a timber house it lands on catches at once)
		"m_range": 25 * 1024,  # x the kind's 90 %: 22 m (the grenadiers' 25; a held house's windows stand high: about 20 m at it)
		"m_min": 3 * 1024,
		"m_damage": 100, "m_ap": 0,
		"m_ammo": 2,        # two pots a man
		"m_reload": 120,
		"m_spread": 60, "m_spread0": 1024,
		"m_speed": 2560,
		"m_arc": 1, "m_lead": 90, "m_long": 50,
		"m_fear": 40,
		"m_obj": 120,       # the batter: 120 a blow at a gate (a ram 160), 80 at a palisade stretch
		"m_hgain": 100, "m_ak": 7,
		"grenades": 1,      # the grenade ability (Auto / Hold / Use now) for the pots
		"batter": 1,        # the batter ability's melee form
		"cost": 7,          # 420 a unit: a warriors' company (100 x 4)
		"climb": 11,
	},
]

## The tribes' tier-2 rows (owner 2026-11-02: "level 2 warriors and canoe men and maroons for the tribes"), appended
## after WEST_LATE so no earlier index moves: derived like WEST_TIERS (TIER_DELTA tier 2, "add", "price_add") from a
## West row by key ("of" may name a WEST_LATE row). They draw the tier-1 row's sprite set. Canoe men and maroons
## have their own TIER_PRICE lines ("canoe": the javelinmen's 120 %, "maroon": the musketeers' 125 %).
const WEST_TIERS2: Array[Dictionary] = [
	{"key": "native_warriors2", "role": "shock", "of": "native_warriors", "tier": 2, "name": "War Band", "short": "War Band",
		"blurb": "Painted veterans of many raids, led by their war-chief's picked men.",
		"price_add": -15},  # 125 %: 500 gold (the light line's 140 % was 560; 2026-11-26)
	{"key": "canoe_raiders2", "role": "skirmish", "of": "canoe_raiders", "tier": 2, "name": "Canoe Captains", "short": "Canoe Capt.",
		"blurb": "The best paddlers and javelin throwers of the coast, who have taken ships from their decks.",
		"add": {"m_damage": 3}},
	{"key": "maroon_vets", "role": "skirmish", "of": "maroons", "tier": 2, "name": "Cimarron Veterans", "short": "Cimarrons",
		"blurb": "Free fighters of the old palenques who have beaten every column sent into the hills.",
		"add": {"m_reload": -50, "m_ammo": 4}},  # reload 15 s (maroons 20 s), 14 rounds (maroons 10): 2026-11-26
]


## (2026-11-05, docs/design/battle_sim.md "A fleet at the shore (as built)") A fleet supporting the shore: its hulls
## lie on the water of a port town's battle (BattleSim "ships", placed by the sim) and its crews may land by boat.
## Appended after every other row so no earlier index moves; never recruited (line "ship", in no roster or picker;
## price 0). "ship_guns": a hull's gun deck as fixed engines (the landed naval guns' numbers: a 400 shot, 450 m, 48 s;
## one engine a gun pair per 8 of the hull's guns, four of the crew at each); "ship_boat": a hull without guns enough
## for one (the canoes, a pinnace), its hands aboard; "ship_marines": a European crew's landing party (the marines,
## paddling ashore in the ship's boats: amphibious); a native crew lands as canoe raiders (their own row).
const SHIP_ROWS: Array[Dictionary] = [
	{
		"key": "ship_guns", "role": "guns_field", "line": "ship", "pack": "west", "name": "Ship's Broadside", "short": "Ship",
		"mel_kind": "none", "mel_street": "none", "mel_front": "none", "fb_kind": "none", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 29, "sprite": 6, "sprite_set": 25, "engine_set": 36,
		"what": "A warship lying off the shore",
		"desc": "A warship anchored off the town with springs on her cables, her broadside run out at the shore: demi-cannon and culverins on the gun deck, four seamen to each. Her roundshot reaches as far as a landed gun's and splinters what it strikes. She cannot move, nobody can board her from the beach, and she fights until enemy guns silence her battery or her gunners are shot down. Her Land order sends a quarter of her crew ashore in the boats.",
		"good_vs": "Anything standing in the open within reach of the shore: columns on the beach, batteries, the quay.",
		"weak_vs": "Guns ashore that answer her, men hidden in the streets behind the houses.",
		"cls": CLS_ART,
		"fixed": 1, "ship": 1,
		"attack": 14, "defence": 14, "armour": 3, "shield": 0, "mshield": 0, "damage": 22,
		"reach": 1024, "mass": 70, "walk": 30, "run": 200, "hp": 75, "cooldown": 12, "morale": 1000,
		"file_sp": 7 * 1024, "rank_sp": 1229, "turn": 0,
		"crew": 4, "crew_min": 2,
		"m_gun": 1, "m_kind": 1,
		"m_range": 450 * 1024, "m_min": 30 * 1024,
		"m_damage": 400, "m_ap": 100,
		"m_ammo": 20, "m_reload": 480,
		"m_spread": 12, "m_spread0": 500,
		"m_speed": 30720, "m_arc": 0, "m_apex": 2,
		"m_pierce": 9, "m_plough": 55 * 1024, "m_fear": 85, "m_obj": 550,
		"arc": 512, "traverse": 2, "deploy": 1, "e_hp": 1200, "cost": 0, "size": 4,
		"m_hgain": 80,
	},
	{
		"key": "ship_boat", "role": "line", "line": "ship", "pack": "west", "name": "Ship's Hands", "short": "Hull",
		"mel_kind": "none", "mel_street": "none", "mel_front": "knife", "fb_kind": "same", "fb_pct": 100, "edge_pct": 0,  # melee doctrine
		"icon": 32, "sprite": 4, "sprite_set": 31,
		"what": "A vessel lying off the shore",
		"desc": "A canoe or a small vessel lying off the shore with a few hands aboard, too lightly armed to fire on the land. She cannot move and nobody can board her from the beach; her Land order sends a quarter of her crew ashore.",
		"good_vs": "Putting men ashore where they are needed.",
		"weak_vs": "Anything that shoots at her hands.",
		"cls": CLS_INF,
		"fixed": 1, "ship": 1,
		"attack": 10, "defence": 10, "armour": 0, "shield": 0, "mshield": 0, "damage": 20,
		"reach": 1024, "mass": 65, "walk": 30, "run": 200, "hp": 80, "cooldown": 12, "morale": 1000,
		"file_sp": 2048, "rank_sp": 2048, "turn": 0,
		"cost": 0, "size": 4, "files0": 4,
	},
	{
		"copy": "marines", "key": "ship_marines", "line": "ship", "name": "Landing Party", "short": "Landing",
		"what": "Marines and seamen landed from the boats",
		"desc": "A quarter of a ship's company sent ashore in the boats: her marines and the best of her seamen, with muskets, cutlasses and boarding pikes. They paddle to the beach or the quay at a crawl and fight as marines once ashore; the men lost are lost to the ship.",
		"amphib": 1,
	},
]

static func wagon_stat(w: int, field: String) -> int:
	if w < 0 or w >= WAGONS.size():
		return 0
	return int(WAGONS[w].get(field, 0))


static func wagon_pace(w: int, horses: int) -> int:
	if w < 0 or w >= WAGONS.size():
		return 0
	var p: Array = WAGONS[w]["pace"]
	return int(p[clampi(horses, 0, p.size() - 1)])


## Every type: the base rows, the derived tier rows, then SPECIAL.
static var TYPES: Array[Dictionary] = _build_types()
static var _by_key := {}
## Indices of the siege types (after the tier rows).
static var TOWER_BOLT: int = BASE.size() + TIERS.size()
static var TOWER_STONE: int = BASE.size() + TIERS.size() + 1
## The Rome rows' count: every row before the West pack's (WEST, WEST_TIERS, FORT_ROWS, WEST_LATE).
static var ROME_N: int = TYPES.size() - WEST.size() - WEST_TIERS.size() - FORT_ROWS.size() - WEST_LATE.size() - WEST_TIERS2.size() \
	- SHIP_ROWS.size()
## The West fort's gun (slice 2c): the last row but WEST_LATE.
static var FORT_GUN: int = TYPES.size() - SHIP_ROWS.size() - WEST_TIERS2.size() - WEST_LATE.size() - FORT_ROWS.size()
## (2026-11-05) A fleet at the shore: the hull rows (SHIP_ROWS, the last rows).
static var SHIP_GUNS: int = TYPES.size() - SHIP_ROWS.size()
static var SHIP_BOAT: int = TYPES.size() - SHIP_ROWS.size() + 1
static var SHIP_MARINES: int = TYPES.size() - SHIP_ROWS.size() + 2


static func _build_types() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b in BASE.size():
		var row: Dictionary = BASE[b].duplicate()
		row["base"] = b
		row["tier"] = 1
		row["line"] = LINES[b]
		row["size"] = BASE_SIZE[b]
		row["price"] = int(row["cost"]) * BASE_SIZE[b]
		out.append(row)
	for t in TIERS:
		var b: int = t["base"]
		out.append(_derived(BASE[b], b, LINES[b], BASE_SIZE[b], t))
	for sp in SPECIAL:
		var row: Dictionary = sp.duplicate()
		row["base"] = out.size()
		row["tier"] = 1
		row["line"] = "siege"
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	for wr in WAGON_ROWS:
		var row: Dictionary = WAGON_CREW.duplicate()
		for k in wr:
			row[k] = wr[k]
		row["base"] = out.size()
		row["line"] = "siege"
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	for br in BEASTS:
		var row: Dictionary = br.duplicate()
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	var first := out.size()
	for lr in LIGHT_MISSILE:
		var row: Dictionary = lr.duplicate()
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	for t in LIGHT_MISSILE_TIERS:
		var b := first
		while str(out[b]["key"]) != str(t["of"]):
			b += 1
		var br: Dictionary = out[b]
		out.append(_derived(br, b, str(br["line"]), int(br["size"]), t))
	first = out.size()
	for gr in GENERAL:
		var row: Dictionary = gr.duplicate()
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	for t in GENERAL_TIERS:
		var b := first
		while str(out[b]["key"]) != str(t["of"]):
			b += 1
		var br: Dictionary = out[b]
		var row := _derived(br, b, str(br["line"]), int(br["size"]), t)
		if int(t.get("plain", 0)) != 0:
			for k in CMD_FIELDS:
				row[k] = 0
			row["icon"] = 6
			row["what"] = "Heavy cavalry"
			row["role"] = "horse_shock"
			row["desc"] = str(t["blurb"])
		out.append(row)
	first = out.size()
	for dr in DOGS:
		var row: Dictionary = dr.duplicate()
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	for lr in LIGHT_ART:
		var row: Dictionary = lr.duplicate()
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	for cr in CHARS:
		var row: Dictionary = cr.duplicate()
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	# A handler row's pack: its row index.
	for t in range(first, out.size()):
		if out[t].has("pack_key"):
			for t2 in range(first, out.size()):
				if str(out[t2]["key"]) == str(out[t]["pack_key"]):
					out[t]["pack_type"] = t2
	# The West pack's rows (after every Rome row: ROME_N).
	first = out.size()
	for wr in WEST:
		var row: Dictionary = {}
		if wr.has("copy"):
			var c := 0
			while str(out[c]["key"]) != str(wr["copy"]):
				c += 1
			row = out[c].duplicate()
		for k in wr:
			if k != "copy":
				row[k] = wr[k]
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	for t in WEST_TIERS:
		var b := first
		while str(out[b]["key"]) != str(t["of"]):
			b += 1
		var br: Dictionary = out[b]
		out.append(_derived(br, b, str(br["line"]), int(br["size"]), t))
	for fr in FORT_ROWS:
		var row: Dictionary = fr.duplicate()
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = 0
		out.append(row)
	for wl in WEST_LATE:
		var row: Dictionary = wl.duplicate()
		row["base"] = out.size()
		row["price"] = int(row["cost"]) * int(row["size"])
		out.append(row)
	for t in WEST_TIERS2:
		var b := first
		while str(out[b]["key"]) != str(t["of"]):
			b += 1
		var br: Dictionary = out[b]
		out.append(_derived(br, b, str(br["line"]), int(br["size"]), t))
	for sr in SHIP_ROWS:
		var row: Dictionary = {}
		if sr.has("copy"):
			var c := 0
			while str(out[c]["key"]) != str(sr["copy"]):
				c += 1
			row = out[c].duplicate()
		for k in sr:
			if k != "copy":
				row[k] = sr[k]
		row["base"] = out.size()
		row["tier"] = 1
		row["price"] = 0
		out.append(row)
	# Roles step 2: skirmishers stand in loose order (at least the javelinmen's
	# 1.8 x 2.0 m; the line keeps its close files): native bowmen and the
	# slingers open up, the rest had it already.
	for row in out:
		if str(row.get("role", "")) == "skirmish":
			row["file_sp"] = maxi(int(row.get("file_sp", DEFAULTS["file_sp"])), SKIRM_FILE_SP)
			row["rank_sp"] = maxi(int(row.get("rank_sp", DEFAULTS["rank_sp"])), SKIRM_RANK_SP)
	# The melee doctrine's fallback weapon (docs/design/battle_sim.md "Unit melee doctrine"): a row whose
	# main weapon needs order (arm_out) and that states no sec_* weapon of its own fights out of order
	# with fb_pct % of its own attack (each tier of its own; its defence stays) and the fallback
	# weapon's own blow (FB_DAMAGE, never more than its main weapon's), at 1 m.
	for row in out:
		if int(row.get("arm_out", 0)) != 0 and not row.has("sec_attack"):
			var fp := int(row.get("fb_pct", DEFAULTS["fb_pct"]))
			row["sec_attack"] = int(row["attack"]) * fp / 100
			row["sec_defence"] = int(row["defence"])  # (his guard, shield and armour stay: arm_def for a loss there)
			row["sec_damage"] = mini(int(FB_DAMAGE.get(str(row.get("fb_kind", "")), row["damage"])), int(row["damage"]))
			row["sec_reach"] = mini(int(row["reach"]), 1024)
			row["fb_sec"] = 1  # (its sec_* weapon is the doctrine's: BattleSim DOC_FB_ON)
	return out


## Derived tier row t (TIERS, LIGHT_MISSILE_TIERS, GENERAL_TIERS) of base row `row0` (type
## index b, line, unit size): the base row plus the tier's TIER_DELTA (attack
## and defence by the line's TIER_SKILL), the row's "add", its own names, and
## the base price times the line's TIER_PRICE (+ "price_add") %.
static func _derived(row0: Dictionary, b: int, line: String, size: int, t: Dictionary) -> Dictionary:
	var tier: int = t["tier"]
	var row: Dictionary = row0.duplicate()
	var delta: Dictionary = TIER_DELTA.get(tier, {})  # (tier 1 variants: none)
	for k in delta:
		var dv := int(delta[k])
		if k == "attack" or k == "defence":
			dv = dv * int(TIER_SKILL.get(line, 100)) / 100
		row[k] = int(row.get(k, DEFAULTS.get(k, 0))) + dv
	var add: Dictionary = t.get("add", {})
	for k in add:
		row[k] = int(row.get(k, DEFAULTS.get(k, 0))) + int(add[k])
	var setv: Dictionary = t.get("set", {})  # (fields the tier states outright: its melee doctrine where it differs)
	for k in setv:
		row[k] = setv[k]
	row["morale"] = mini(int(row["morale"]), 1000)
	for k in ["key", "name", "short"]:
		row[k] = t[k]
	row["desc"] = str(t["blurb"]) + " " + str(row0["desc"])
	if t.has("role"):
		row["role"] = t["role"]
	if t.has("sprite_set"):
		row["sprite_set"] = t["sprite_set"]  # (view only: a tier row may draw its own set)
	row["base"] = b
	row["tier"] = tier
	row["line"] = line
	row["size"] = size
	var pct: int = (TIER_PRICE[line][tier - 2] if tier >= 2 else 100) + int(t.get("price_add", 0))
	var price: int = int(row0["cost"]) * size * pct / 100
	row["price"] = price
	row["cost"] = maxi((price + size / 2) / size, 1)
	return row


## Index of the type with this key, -1 if none.
static func index_of(key: String) -> int:
	if _by_key.is_empty():
		for t in TYPES.size():
			_by_key[str(TYPES[t]["key"])] = t
	return int(_by_key.get(key, -1))


static func key_of(ty: int) -> String:
	return str(TYPES[ty]["key"])


## Base type (tier 1 of the line) of any type.
static func base_of(ty: int) -> int:
	return int(TYPES[ty]["base"])


static func tier_of(ty: int) -> int:
	return int(TYPES[ty]["tier"])


static func line_of(ty: int) -> String:
	return str(TYPES[ty]["line"])


## Full-strength unit size (soldiers; artillery: crews).
static func size_of(ty: int) -> int:
	return int(TYPES[ty]["size"])


## Campaign recruitment price of a full unit.
static func price_of(ty: int) -> int:
	return int(TYPES[ty]["price"])


static func count() -> int:
	return TYPES.size()


## Field of a type row, falling back to DEFAULTS.
static func stat(ty: int, key: String) -> int:
	var row: Dictionary = TYPES[ty]
	if row.has(key):
		return int(row[key])
	return int(DEFAULTS[key])


## Display text of a type row ("" if missing). View only.
static func text(ty: int, key: String) -> String:
	return str(TYPES[ty].get(key, ""))


static func cls(ty: int) -> int:
	return stat(ty, "cls")


## The role of a row (a key of ROLES). The sim reads it since roles step 2 (BattleSim t_role:
## the skirmishers' loose order and cover drift, the caracole, the batter order).
static func role(ty: int) -> String:
	return str(TYPES[ty].get("role", ""))


## Roles step 2 (docs/design/battle_sim.md "Roles, step 2 (as built)"): the loose order of the
## `skirmish` role (a floor on the rows' spacing, _build_types).
const SKIRM_FILE_SP := 1843
const SKIRM_RANK_SP := 2048

## The abilities (BattleSim ab_* state: Auto / Hold / Use now per unit, ORDER_ABILITY).
const AB_PISTOL := 0    # pistols at contact: a point-blank shot in each of a man's first melee rounds
const AB_GRENADE := 1   # grenades: thrown at a formed block, a held door or a gate in range
const AB_CARACOLE := 2  # horse_skirmish riders with a firearm: ride to range, fire, retire; charge only when ordered
const AB_BATTER := 3    # guns_siege: target walls or buildings when ordered
const AB_ROLL := 4      # the countermarch (docs/AI.md 44.2): a West gun foot line's ranks fire in turn, a rolling fire
const AB_N := 5
## The melee doctrine's values (tests/doctrine_test.gd checks every row against them).
const MEL_KINDS: Array[String] = ["sword", "spear", "pike", "shot", "missile", "skirm", "close", "cav_shock", "cav_missile",
	"crew", "char", "beast", "none"]
const MEL_FRONTS: Array[String] = ["sword", "short_sword", "spear", "pike", "bayonet", "cutlass", "hanger", "clubbed_musket", "club", "axe",
	"machete", "knife", "javelin", "lance", "tusks", "bite", "staff", "none"]
const FB_KINDS: Array[String] = ["same", "short_sword", "sword", "none"]
## The fallback weapon's own blow (damage): a short sword as the pikes' sec_damage.
const FB_DAMAGE := {"short_sword": 24}
## How a unit stands in a town's street (the doctrine of 2026-11-28; BattleSim.t_street keeps this order from 1 and
## reads cover_line, shot taking cover in a town firefight; the other values are data only so far).
const STREET_KINDS: Array[String] = [
	"cover_line",  # breaks ranks to cover along the street; a line across the street when charged, in melee or on Hold
	"line",        # stays formed, a line across the street
	"loose",       # loose order from cover; falls back when charged if it carries missiles
	"column",      # in column, the width of the street at most
	"crew",        # a battery and its crew, filing through
	"single",      # a single figure (characters)
	"none"]        # never on a street (ships)
const MEL_FIELDS: Array[String] = ["mel_kind", "mel_front", "fb_kind", "fb_pct", "edge_pct", "mel_street"]
const AB_NAMES: Array[String] = ["Pistols", "Grenades", "Caracole", "Batter", "Countermarch"]
const AB_AUTO := 0
const AB_HOLD := 1
const AB_NOW := 2
const AB_STATE_NAMES: Array[String] = ["Auto", "Hold", "Use now"]


## The abilities a row has (a bit per AB_*), from its role and its row: pistols where the row
## carries a brace ("pistols"), grenades where its missile is the grenade (or "grenades", the hook
## for later rows), the caracole for horse_skirmish riders with a firearm (cavalry class: the
## pistoleers, cuirassiers, dragoons; Rome's light horse are missile troops already), batter for
## guns_siege.
static func abilities(ty: int) -> int:
	var m := 0
	if stat(ty, "pistols") > 0:
		m |= 1 << AB_PISTOL
	var gk := ammo_index("grenade")
	if (gk >= 0 and stat(ty, "m_ak") == gk) or stat(ty, "grenades") > 0:
		m |= 1 << AB_GRENADE
	if role(ty) == "horse_skirmish" and cls(ty) == CLS_CAV and stat(ty, "m_ammo") > 0 and stat(ty, "m_gun") != 0:
		m |= 1 << AB_CARACOLE
	if role(ty) == "guns_siege" or stat(ty, "batter") > 0:
		m |= 1 << AB_BATTER
	# The countermarch: West gun foot companies that stand in a line (a powder weapon, foot, a man a
	# weapon, missile class, not a skirmish row: the drill is line drill; no gun, rider or Rome row).
	if ty >= ROME_N and stat(ty, "m_gun") != 0 and cls(ty) == CLS_MISSILE and stat(ty, "mount") == MOUNT_FOOT \
			and stat(ty, "crew") <= 1 and stat(ty, "skirm") == 0:
		m |= 1 << AB_ROLL
	return m


## The role table row of a type.
static func role_info(ty: int) -> Dictionary:
	return ROLES.get(role(ty), {})


## The selection filter group of a type (a FILTER_GROUPS key): its role's group, except that a
## mounted command row (a general's guard, a mounted hero) goes under "horse".
static func filter_group(ty: int) -> String:
	var r := role(ty)
	if r == "command" and stat(ty, "mount") != MOUNT_FOOT:
		return "horse"
	return str(ROLES.get(r, {}).get("group", "line"))


## The role keys in display order (the Roles page, the book's groups).
const ROLE_ORDER: Array[String] = ["line", "skirmish", "missile", "shock", "horse_shock", "horse_skirmish",
	"guns_field", "guns_siege", "command", "beast"]

## The selection bar's filter groups, in order: key -> label. A role's "group" is one of these
## (command: a mounted general under horse, a foot hero or agent under line; beast: horse).
const FILTER_GROUPS := {"line": "Line", "skirmish": "Skirmish", "shock": "Shock", "horse": "Horse", "guns": "Guns"}

## Role table (docs/design/battle_sim.md "Roles and abilities"). View only: colour is a hex string,
## "plays" the two-line "plays as" text of the badge's tooltip, the book and the Keys page.
const ROLES := {
	"line": {"name": "Line", "short": "Line", "glyph": "line", "colour": "5b8fd6", "group": "line",
		"plays": "Hold formation: volley or fight at will, some men ducking for partial cover, no explosives.\nThe blade when engaged; the anvil of the army."},
	"skirmish": {"name": "Skirmishers", "short": "Skirm", "glyph": "scatter", "colour": "7fb069", "group": "skirmish",
		"plays": "Loose order, every man to cover; occupy houses, ambush, fall back when charged.\nShort abilities: pistols, grenades, javelins."},
	"missile": {"name": "Missile", "short": "Missile", "glyph": "bow", "colour": "d6a64b", "group": "skirmish",
		"plays": "Formed volleys at range, no cover craft.\nHelpless in melee: keep them behind the line."},
	"shock": {"name": "Shock", "short": "Shock", "glyph": "blade", "colour": "d65b4f", "group": "shock",
		"plays": "The charge, a breach, a door, a gate.\nPoor at holding: send them in, do not leave them standing."},
	"horse_shock": {"name": "Shock horse", "short": "Horse", "glyph": "horse", "colour": "b8743a", "group": "horse",
		"plays": "Lancers and heavy horse: the charge on a flank or a loosened front.\nStopped by pikes and spears."},
	"horse_skirmish": {"name": "Light horse", "short": "Lt horse", "glyph": "horse_dot", "colour": "c9a23a", "group": "horse",
		"plays": "Ride in, fire, retire; charge only when ordered.\nHunt skirmishers and guns, run down the broken."},
	"guns_field": {"name": "Field guns", "short": "Guns", "glyph": "gun", "colour": "8f8f98", "group": "guns",
		"plays": "Shoot at men: bolts, scorpions, falconets, culverins.\nCheap and fierce behind the line, helpless if reached."},
	"guns_siege": {"name": "Siege guns", "short": "Siege", "glyph": "gun_big", "colour": "6e6e78", "group": "guns",
		"plays": "Shoot at walls and buildings: stone throwers, heavy guns, mortars.\nSlow to set up; pull down what men hide behind."},
	"command": {"name": "Command", "short": "Cmd", "glyph": "flag", "colour": "e0c040", "group": "line",
		"plays": "Generals, heroes and agents: their presence steadies or empowers the men near.\nKeep them out of the fighting; losing them hurts."},
	"beast": {"name": "Beasts", "short": "Beast", "glyph": "beast", "colour": "a0623c", "group": "horse",
		"plays": "Elephants and camels: terror and weight against horse and foot.\nUncontrolled when hurt: keep your own ranks clear."},
}


## The content pack a row belongs to ("rome" or "west"). View and pickers, and the
## row lists of the batch 3 hooks (row_named).
static func pack_of(ty: int) -> String:
	return str(TYPES[ty].get("pack", "rome"))


## Batch 3 hooks (a character row's "au_roles" and "parley_vs"): the list names type ty by
## its role (a ROLES key), its pack ("rome" / "west") or its key (its own or its base row's).
static func row_named(lst: Array, ty: int) -> bool:
	for e in lst:
		var k := str(e)
		if k == role(ty) or k == pack_of(ty) or k == key_of(ty) or k == key_of(base_of(ty)):
			return true
	return false


## ------------------------------------------------------ ammunition kinds ---
## docs/DESIGN.md "Ammunition kinds". A missile weapon shoots its standard
## kind (the type's m_ak); a unit may also carry one special kind that rides
## on the same weapon (its "base"), a fixed share of its load, and the player
## (or the AI) chooses which it shoots (BattleSim ORDER_AMMO). The sim copies
## every field into packed arrays (t_k_*) and applies each generically: no
## code branches on a kind. Which special kind a campaign unit carries comes
## from campaign/cdata.gd AMMO_AVAIL (faction and building). All ints:
##   base    -1: a standard kind; else the standard kind it replaces
##   share   % of the load carried as this kind (special kinds)
##   dmg     damage against men and engines, % of the weapon's
##   obj     damage against gates, towers, rams, ladders and wagons, % of the weapon's
##   ap      armour piercing: points added to the weapon's m_ap
##   pierce  victims per shot (bolts, stones), % of the weapon's m_pierce
##   range   % of the weapon's range
##   rate    time to reload, % of the weapon's
##   fear    morale lost by a unit for each man of it hit (artillery: added fright)
##   blast   extra blast radius where it lands (sim units; stones)
##   fire    % chance it sets a wooden thing it lands on alight (gate, tower,
##           engine, ladders, ram, wagon); a man it hits sets his unit burning
##   poison  1: a man it strikes and does not kill poisons his unit (BattleSim
##           u_poisoned: one man in POISON_PER dies every POISON_T)
##   wagon   standard kinds: what a hand cart carries of it (WAGONS stock_pct)
## Display only: key, name, short (the HUD toggle's word), desc.
## Special kinds are never strictly better than the standard one: each pays
## in range, rate or damage for what it adds (one-line reasons below).
const AMMO: Array[Dictionary] = [
	{"key": "arrows", "name": "Arrows", "short": "arrows", "base": -1, "share": 100, "dmg": 100, "obj": 100,
		"ap": 0, "pierce": 100, "range": 100, "rate": 100, "fear": 0, "blast": 0, "fire": 0, "wagon": 1600,
		"desc": "The bow's standard arrows."},
	{"key": "javelins", "name": "Javelins", "short": "javelins", "base": -1, "share": 100, "dmg": 100, "obj": 100,
		"ap": 0, "pierce": 100, "range": 100, "rate": 100, "fear": 0, "blast": 0, "fire": 0, "wagon": 240,
		"desc": "Standard throwing javelins."},
	{"key": "bolts", "name": "Bolts", "short": "bolts", "base": -1, "share": 100, "dmg": 100, "obj": 100,
		"ap": 0, "pierce": 100, "range": 100, "rate": 100, "fear": 0, "blast": 0, "fire": 0, "wagon": 22,
		"desc": "The bolt thrower's standard bolts."},
	{"key": "stones", "name": "Stones", "short": "stones", "base": -1, "share": 100, "dmg": 100, "obj": 100,
		"ap": 0, "pierce": 100, "range": 100, "rate": 100, "fear": 0, "blast": 0, "fire": 0, "wagon": 16,
		"desc": "Plain dressed stones."},
	# Fire arrows: 70 % damage, 85 % range, 125 % reload (lit before each
	# shot) pay for a morale shock of 3 a man hit and fire (35 %).
	{"key": "fire_arrows", "name": "Fire arrows", "short": "fire", "base": 0, "share": 33, "dmg": 70, "obj": 100,
		"ap": 0, "pierce": 100, "range": 85, "rate": 125, "fear": 3, "blast": 0, "fire": 35,
		"desc": "Pitch-soaked arrows, a third of the quiver: weaker and shorter than arrows, but they set gates, towers, engines, rams and wagons alight and a unit they burn loses heart."},
	# Heavy bolts: +35 % damage, +10 armour piercing, 140 % victims and 150 %
	# against towers and gates, paid for with 75 % range and 140 % reload.
	{"key": "heavy_bolts", "name": "Heavy bolts", "short": "heavy", "base": 2, "share": 33, "dmg": 135, "obj": 150,
		"ap": 10, "pierce": 140, "range": 75, "rate": 140, "fear": 0, "blast": 0, "fire": 0,
		"desc": "Heavier bolts, a third of the load: they hit harder and go through more men and armour, at a shorter range and a slower rate."},
	# Fire javelins: as fire arrows for the thrown kind (75 % damage, 85 %
	# range, 120 % reload; fear 3, fire 35).
	{"key": "fire_javelins", "name": "Fire javelins", "short": "fire", "base": 1, "share": 33, "dmg": 75, "obj": 100,
		"ap": 0, "pierce": 100, "range": 85, "rate": 120, "fear": 3, "blast": 0, "fire": 35,
		"desc": "Burning javelins, a third of the load: weaker and shorter, but they set wooden things alight and a unit they burn loses heart."},
	# Fire pots: 200 % against gates and towers and fire (70 %), but only 55 %
	# against men, 90 % range, 110 % reload; +30 fright.
	{"key": "fire_pots", "name": "Fire pots", "short": "pots", "base": 3, "share": 33, "dmg": 55, "obj": 200,
		"ap": 0, "pierce": 100, "range": 90, "rate": 110, "fear": 30, "blast": 0, "fire": 70,
		"desc": "Clay pots of burning pitch, a third of the load: hard on gates, towers and wooden things, which they set alight; less against men."},
	# Explosive: a burst 4 m round where it lands (the stone's 0.9 m + 3.12 m;
	# aoe: every man in it struck, full damage at the centre to a third at
	# the edge, the survivors thrown 1-2 m and down ~2.5 s; no plough) against
	# men and engines (+40 fright), but 50 % against walls, 85 % range, 125 %
	# reload and a fifth of the load.
	{"key": "explosive", "name": "Explosive stones", "short": "blast", "base": 3, "share": 20, "dmg": 100, "obj": 50,
		"ap": 0, "pierce": 130, "range": 85, "rate": 125, "fear": 40, "blast": 3196, "fire": 0, "aoe": 1,
		"desc": "Rare charges that burst where they land, a fifth of the load: a wide blast against men and engines, weak against walls, shorter and slower."},
	# Sling stones (index 9): the slingers' standard kind; a hand cart
	# carries as many as arrows (small missiles by the bag).
	{"key": "sling", "name": "Sling stones", "short": "sling", "base": -1, "share": 100, "dmg": 100, "obj": 100,
		"ap": 0, "pierce": 100, "range": 100, "rate": 100, "fear": 0, "blast": 0, "fire": 0, "wagon": 1600,
		"desc": "Smooth river stones for the sling."},
	# Lead bullets: 130 % damage and +20 armour piercing (cast lead, heavier
	# for its size), paid for with 85 % range (a special kind is never
	# strictly better) and a third of the bag.
	{"key": "lead_bullets", "name": "Lead bullets", "short": "lead", "base": 9, "share": 33, "dmg": 130, "obj": 100,
		"ap": 20, "pierce": 100, "range": 85, "rate": 100, "fear": 0, "blast": 0, "fire": 0,
		"desc": "Cast lead sling bullets, a third of the bag: they hit harder and bite through some armour, at a shorter range."},
	# (Caribbean batch 1, 2026-10-23) Grenade: the grenadiers' and boarding grenadiers' standard kind (a lobbed
	# stone, m_kind 2): a burst 3 m round where it lands (aoe: every man in it struck, full damage at the
	# centre to a third at the edge, the survivors thrown and down), no plough. obj 20 % of a stone (was 27) against
	# gates and towers (about 72 a throw since 2026-11-13, was 97 with obj 27: 360 x obj %, the kind's obj is what
	# the lobbed landing reads; a door in a handful of throws; the Brethren's boarding grenadiers share the kind).
	{"key": "grenade", "name": "Grenades", "short": "grenades", "base": -1, "share": 100, "dmg": 100, "obj": 20,
		"ap": 0, "pierce": 100, "range": 100, "rate": 100, "fear": 0, "blast": 3072, "fire": 0, "aoe": 1, "wagon": 0,
		"desc": "Iron grenades with a slow match, lobbed over friends: a burst 3 m wide that throws men down."},
	# Shell: the mortar's kind, a burst 4 m round; obj 111 % of a stone against gates, towers and walls
	# (about 400 a shell: the row's m_obj 500 at the bolt's 80 per 100).
	{"key": "shell", "name": "Mortar shells", "short": "shells", "base": -1, "share": 100, "dmg": 100, "obj": 111,
		"ap": 0, "pierce": 100, "range": 100, "rate": 100, "fear": 0, "blast": 4096, "fire": 0, "aoe": 1, "wagon": 0,
		"desc": "Hollow iron shells lobbed high over walls: a burst 4 m wide where they land."},
	# (Caribbean batch 2, 2026-10-24) Poisoned arrows (index 13): the native bowmen's special kind, a third of the
	# quiver. 67 % damage (a third below the plain arrow) and 67 % against gates and towers pay for the poison: a
	# man struck and not killed poisons his unit (BattleSim u_poisoned), which then loses men over time.
	{"key": "poison_arrows", "name": "Poisoned arrows", "short": "poison", "base": 0, "share": 33, "dmg": 67, "obj": 67,
		"ap": 0, "pierce": 100, "range": 100, "rate": 100, "fear": 0, "blast": 0, "fire": 0, "poison": 1,
		"desc": "Arrows tipped with poison, a third of the quiver: weaker than arrows, but a man they wound sickens and dies later; a unit they strike keeps losing men and heart after the shooting stops."},
]
## Fields of AMMO the sim reads, in t_k_* order (BattleSim._load_types).
const AMMO_FIELDS: Array[String] = ["base", "share", "dmg", "obj", "ap", "pierce", "range", "rate", "fear",
	"blast", "fire", "aoe", "poison"]
static var _ak_by_key := {}


## Index of the ammunition kind with this key, -1 if none ("" too).
static func ammo_index(key: String) -> int:
	if _ak_by_key.is_empty():
		for k in AMMO.size():
			_ak_by_key[str(AMMO[k]["key"])] = k
	return int(_ak_by_key.get(key, -1))


## Field of ammunition kind k (0 if out of range).
static func ammo_stat(k: int, field: String) -> int:
	if k < 0 or k >= AMMO.size():
		return 0
	return int(AMMO[k].get(field, 0))


static func ammo_text(k: int, field: String) -> String:
	if k < 0 or k >= AMMO.size():
		return ""
	return str(AMMO[k].get(field, ""))


## Special kinds that ride on unit type ty's weapon, in table order.
static func ammo_specials(ty: int) -> Array[int]:
	var out: Array[int] = []
	var std := stat(ty, "m_ak")
	if std < 0:
		return out
	for k in AMMO.size():
		if int(AMMO[k]["base"]) == std:
			out.append(k)
	return out
