extends RefCounted
## Ship types of the real-time sea battle (sim/sea_sim.gd; docs/DESIGN.md
## "Sea battles (as built, N3a)"). Data only, integers. The keys are the
## campaign's ship keys (campaign/data/west_ships.gd), so a campaign fleet's
## ships go into a battle by key; the campaign rows hold the strategic
## numbers (cost, upkeep, places, pace a turn), these the battle's.
##
## Rule of cool over reality: speeds about twice a real ship's, gun ranges
## and broadsides compressed so a frigate duel decides in a few minutes.
##
## Fields:
##   len, beam   metres (drawing, collision, target size)
##   vmax        top speed in dm/s on the best point of sail, full sail (the
##               wind scales it by the angle off it: sim/sea_sim.gd drive;
##               no tacking since 2026-11-12, so no no-go zone)
##   turn        rate of turn in deg/s x 10 with steerage way
##   guns        guns a side (a broadside)
##   gun         damage of one hit (shot weight)
##   range       metres (round shot; chain at CHAIN_RANGE_PCT, grape at
##               GRAPE_RANGE_PCT of it)
##   hull, crew  at 100 % (the campaign ship's h / c are % of these)
##   rig         rigging points (chain shot; speed falls with it)
##   reload      seconds to reload a broadside with a full gun crew
##   draft       0 shallow (crosses shoals), 1 deep (runs aground on them)
##   oars        1 rowed: the wind does not drive it
##   board       boarding quality %
##   fire        1: a fire ship (no guns; sailed at the enemy, lit, abandoned
##               by her skeleton crew; she sets alight whatever she touches)
##   masts       (optional, sailing rows) masts for the deck melee's cells and
##               the drawing: 1 (the sloop), 2 (the brigantine, the fire ship),
##               default 3; rowed rows have none
##   canoe       (optional) 1: a native dugout (the war canoe, the piragua, the
##               great canoe, the fire canoe): rowed, but never a war galley
##               (is_galley) even without guns
##   deck        (2026-11-16, the dead zone) height class of her gun deck and
##               freeboard: DECK_LOW 0 (open craft and low hulls: the sloop,
##               the dugouts, the oared galleys of the line's lower rates),
##               DECK_MID 1 (brigantine, frigate, fire ship, corbita, the
##               quinqueremes), DECK_TALL 2 (galleon, ship of the line).
##               A tall ship's great guns cannot be depressed onto a low
##               craft close alongside (DEAD_ZONE_M); her crew's muskets can
##               (SMALL_ARMS_*, sim/sea_sim.gd _small_arms)
## Galleys (Rome's navy, R1; docs/design/sea.md "Rome's navy"), 0 on every
## sailing row and the war canoe:
##   ram         hull damage quality of her bronze ram (0: none); a blow does
##               ram x closing speed / RAM_DIV (sim/sea_sim.gd), x2 on the beam
##   corvus      1: a boarding bridge (grapples at any relative speed up to
##               CORVUS_REL and her boarders fight as on their own deck)
##   marines     deck fighters aboard, added to the scenario's troops (kit
##               DECK_MARINES unless the scenario gives one); they throw at
##               MSL_M before contact every `reload` seconds
##   dash        seconds of ramming speed (the stroke at `vmax`) before the
##               rowers tire; cruise is CRUISE_PCT % of `vmax` (0: no meter,
##               `vmax` always, as the war canoe)

const ROWS: Array[Dictionary] = [
	{"key": "sloop", "name": "Sloop", "len": 20, "beam": 6, "vmax": 95, "turn": 90,
		"guns": 4, "gun": 4, "range": 220, "hull": 300, "crew": 60, "rig": 200, "reload": 10, "draft": 0, "oars": 0,
		"board": 105, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "masts": 1, "deck": 0},
	{"key": "brigantine", "name": "Brigantine", "len": 26, "beam": 7, "vmax": 88, "turn": 72,
		"guns": 7, "gun": 5, "range": 240, "hull": 450, "crew": 90, "rig": 280, "reload": 11, "draft": 0, "oars": 0,
		"board": 105, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "masts": 2, "deck": 1},
	{"key": "frigate", "name": "Frigate", "len": 40, "beam": 10, "vmax": 82, "turn": 55,
		"guns": 15, "gun": 8, "range": 280, "hull": 700, "crew": 200, "rig": 420, "reload": 12, "draft": 1, "oars": 0,
		"board": 100, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "deck": 1},
	{"key": "galleon", "name": "Galleon", "len": 44, "beam": 13, "vmax": 60, "turn": 34,
		"guns": 20, "gun": 9, "range": 270, "hull": 1100, "crew": 300, "rig": 520, "reload": 17, "draft": 1, "oars": 0,
		"board": 110, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "deck": 2},
	{"key": "ship_of_the_line", "name": "Ship of the line", "len": 54, "beam": 15, "vmax": 68, "turn": 40,
		"guns": 35, "gun": 12, "range": 300, "hull": 1500, "crew": 500, "rig": 700, "reload": 14, "draft": 1, "oars": 0,
		"board": 100, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "deck": 2},
	{"key": "war_canoe", "name": "War canoe", "len": 13, "beam": 3, "vmax": 98, "turn": 120,
		"guns": 1, "gun": 3, "range": 120, "hull": 100, "crew": 40, "rig": 0, "reload": 8, "draft": 0, "oars": 1,
		"board": 120, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "canoe": 1, "deck": 0},
	# (N3c) An old hull filled with tar, brimstone and brushwood, crewed by a
	# dozen volunteers who light her and take to the boat.
	{"key": "fire_ship", "name": "Fire ship", "len": 22, "beam": 6, "vmax": 95, "turn": 70,
		"guns": 0, "gun": 0, "range": 0, "hull": 420, "crew": 14, "rig": 180, "reload": 10, "draft": 0, "oars": 0,
		"board": 60, "fire": 1, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "masts": 2, "deck": 1},
	# (R1, Rome's navy) Oared war galleys: no guns; deck missiles before
	# contact, the ram, and (Rome's quinquereme) the corvus.
	{"key": "lembos", "name": "Lembos", "len": 20, "beam": 4, "vmax": 100, "turn": 110,
		"guns": 0, "gun": 0, "range": 0, "hull": 120, "crew": 50, "rig": 0, "reload": 8, "draft": 0, "oars": 1,
		"board": 100, "ram": 0, "corvus": 0, "marines": 50, "dash": 45, "deck": 0},
	{"key": "trireme", "name": "Trireme", "len": 37, "beam": 6, "vmax": 92, "turn": 80,
		"guns": 0, "gun": 0, "range": 0, "hull": 260, "crew": 200, "rig": 0, "reload": 8, "draft": 0, "oars": 1,
		"board": 100, "ram": 100, "corvus": 0, "marines": 20, "dash": 40, "deck": 0},
	{"key": "quinquereme", "name": "Quinquereme", "len": 45, "beam": 7, "vmax": 84, "turn": 60,
		"guns": 0, "gun": 0, "range": 0, "hull": 420, "crew": 300, "rig": 0, "reload": 8, "draft": 1, "oars": 1,
		"board": 110, "ram": 140, "corvus": 1, "marines": 120, "dash": 35, "deck": 1},
	{"key": "quinquereme_p", "name": "Punic quinquereme", "len": 45, "beam": 7, "vmax": 84, "turn": 60,
		"guns": 0, "gun": 0, "range": 0, "hull": 440, "crew": 300, "rig": 0, "reload": 8, "draft": 1, "oars": 1,
		"board": 105, "ram": 140, "corvus": 0, "marines": 40, "dash": 35, "deck": 1},
	# (R2) The sailing merchantman: no guns, a handful of sailors; sailed, not rowed.
	{"key": "corbita", "name": "Corbita", "len": 28, "beam": 9, "vmax": 55, "turn": 40,
		"guns": 0, "gun": 0, "range": 0, "hull": 300, "crew": 30, "rig": 300, "reload": 10, "draft": 0, "oars": 0,
		"board": 60, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "deck": 1},
	# (2026-11-01) The natives' heavier dugouts (campaign/data/west_ships.gd): appended, so every older row
	# keeps its index (a battle's s_type). The piragua between the war canoe and the sloop, the great canoe a
	# trunk as long as a galley with no gun, the fire canoe the fire ship's numbers in a dugout.
	{"key": "piragua", "name": "Piragua", "len": 18, "beam": 3, "vmax": 100, "turn": 110,
		"guns": 1, "gun": 3, "range": 120, "hull": 180, "crew": 60, "rig": 1, "reload": 8, "draft": 0, "oars": 1,
		"board": 160, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "canoe": 1, "deck": 0},
	{"key": "great_canoe", "name": "Great canoe", "len": 24, "beam": 3, "vmax": 92, "turn": 100,
		"guns": 0, "gun": 0, "range": 0, "hull": 260, "crew": 80, "rig": 0, "reload": 8, "draft": 0, "oars": 1,
		"board": 150, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "canoe": 1, "deck": 0},
	{"key": "fire_canoe", "name": "Fire canoe", "len": 13, "beam": 3, "vmax": 95, "turn": 70,
		"guns": 0, "gun": 0, "range": 0, "hull": 60, "crew": 10, "rig": 0, "reload": 10, "draft": 0, "oars": 1,
		"board": 60, "fire": 1, "ram": 0, "corvus": 0, "marines": 0, "dash": 0, "canoe": 1, "deck": 0},
]

## (2026-11-16, the owner: "The galleons cannons could not point downward, so a canoe raider that has come
## alongside them should be safe for boarding.") The dead zone: metres (centre to centre) inside which a
## shooter of deck class [row] cannot bear her great guns on a target of class [column]; 0 none. Tall onto
## low only: equal classes and tall onto middle none.
const DECK_LOW := 0
const DECK_MID := 1
const DECK_TALL := 2
const DECK_NAMES := ["low", "middle", "tall"]
const DEAD_ZONE_M := [[0, 0, 0], [0, 0, 0], [60, 0, 0]]
## ... and her crew's small arms (muskets, swivels at the rail) at a low enemy craft inside it, not grappled:
## every SMALL_ARMS_TICKS, men killed = her crew x her crew kit's shot % x SMALL_ARMS_PM / 100000 (the
## remainder a roll), shared over the craft in her zone; at SMALL_ARMS_GRAP_PCT % while she is grappled.
const SMALL_ARMS_TICKS := 20
const SMALL_ARMS_PM := 70
const SMALL_ARMS_GRAP_PCT := 50

const CHAIN_RANGE_PCT := 80
const GRAPE_RANGE_PCT := 40
const MEN_PER_GUN := 4        # gun crew a side for a full-speed reload

const SHOT_ROUND := 0         # the hull (and splinters among the crew)
const SHOT_CHAIN := 1         # the rigging: speed
const SHOT_GRAPE := 2         # the crew, at short range
const SHOT_NAMES := ["Round shot", "Chain shot", "Grape"]

# ---- deck melee (N3b; sim/sea_sim.gd "deck melee") ----
## The sailors' arms by crew kit (a scenario ship's "ck": the faction key;
## anything else "navy"): atk / def (melee, armour and buckler counted in
## def), shot (% of the men hitting with a pistol / musket / bow volley),
## rng (cells of DECK_CELL_M), shots (volleys before it is cold steel only;
## 0: none), rl (ticks to reload between them).
const DECK_CREWS := {
	"navy": {"atk": 26, "def": 22, "shot": 18, "rng": 3, "shots": 1, "rl": 0, "arms": "cutlass and pistol"},
	"england": {"atk": 27, "def": 24, "shot": 22, "rng": 3, "shots": 1, "rl": 0, "arms": "cutlass, pistol and pike"},
	"dutch": {"atk": 27, "def": 24, "shot": 22, "rng": 3, "shots": 1, "rl": 0, "arms": "cutlass, pistol and pike"},
	"france": {"atk": 30, "def": 22, "shot": 20, "rng": 3, "shots": 1, "rl": 0, "arms": "boarding axe and pistol"},
	"new_spain": {"atk": 28, "def": 28, "shot": 14, "rng": 3, "shots": 1, "rl": 0, "arms": "sword and buckler"},
	"tierra_firme": {"atk": 28, "def": 28, "shot": 14, "rng": 3, "shots": 1, "rl": 0, "arms": "sword and buckler"},
	"brethren": {"atk": 34, "def": 22, "shot": 28, "rng": 3, "shots": 2, "rl": 0, "arms": "cutlass, axe and a brace of pistols"},
	"miskito": {"atk": 30, "def": 20, "shot": 14, "rng": 6, "shots": 3, "rl": 25, "arms": "club, spear and bow"},
	"itza": {"atk": 30, "def": 22, "shot": 12, "rng": 6, "shots": 3, "rl": 25, "arms": "obsidian club and bow"},
	# (R2, Rome's navy) The Mediterranean: Rome's legionaries aboard, Carthage's marines with javelins and
	# slings, the Greek cities' epibatai (hoplites at sea). Iberians and Gauls: the "navy" fallback.
	"rome": {"atk": 30, "def": 29, "shot": 10, "rng": 3, "shots": 1, "rl": 0, "arms": "gladius, scutum and pila"},
	"carthage": {"atk": 27, "def": 25, "shot": 18, "rng": 6, "shots": 2, "rl": 30, "arms": "spear, javelin and sling"},
	"macedon": {"atk": 29, "def": 30, "shot": 12, "rng": 4, "shots": 2, "rl": 30, "arms": "sarissa, hoplite shield and javelin"},
	"epirus": {"atk": 29, "def": 30, "shot": 12, "rng": 4, "shots": 2, "rl": 30, "arms": "spear, hoplite shield and javelin"},
	"greeks": {"atk": 28, "def": 30, "shot": 14, "rng": 4, "shots": 2, "rl": 30, "arms": "epibatai: spear, shield and bow"},
	"syracuse": {"atk": 28, "def": 30, "shot": 14, "rng": 4, "shots": 2, "rl": 30, "arms": "epibatai: spear, shield and bow"},
}
## Soldiers aboard (troops without a kit): musket and bayonet.
const DECK_TROOPS := {"atk": 26, "def": 24, "shot": 24, "rng": 6, "shots": 2, "rl": 120}
## Troops by their unit line (sim/unit_types.gd "line"): their volley at deck
## range [shot %, cells, volleys, reload ticks]; atk / def from the row
## (attack; defence + armour + shield / 2).
const DECK_LINE_SHOT := {"musket": [26, 7, 2, 120], "buccaneer": [34, 8, 2, 140], "pistol": [30, 3, 2, 0],
	"archer": [12, 6, 3, 25], "javelin": [16, 3, 1, 0], "sling": [10, 5, 2, 20],
	"grenadier": [30, 3, 2, 0], "dragoon": [26, 7, 2, 240],
	# (batch 2) the marines' deck volley: a better shot than the line's; the militia's a worse one
	"marine": [30, 7, 2, 100], "militia": [20, 7, 2, 160]}
## Per unit key where the line cannot tell them apart (the boarding grenadiers are of the cutlass men's "heavy"
## line): the same four numbers. Two grenades at deck range, no reload.
const DECK_UNIT_SHOT := {"boarding_grenadiers": [30, 3, 2, 0]}
## (R1) A galley's marines when the scenario gives the troops no kit: armoured
## spearmen and javelins (the javelin line of DECK_LINE_SHOT).
const DECK_MARINES := {"atk": 30, "def": 30, "line": "javelin"}
const DECK_CAPTAIN_ATK := 250  # % of his crew's atk (the captain and his mates: CAPTAIN_MEN men)
const DECK_CAPTAIN_DEF := 200
const DECK_CAPTAIN_MEN := 3


## (2026-11-16) Deck height class of row i (DECK_LOW / DECK_MID / DECK_TALL).
static func deck(i: int) -> int:
	return clampi(stat(i, "deck"), DECK_LOW, DECK_TALL)


## Metres inside which row a's great guns cannot bear on row b (0: they always can).
static func dead_zone_m(a: int, b: int) -> int:
	return int(DEAD_ZONE_M[deck(a)][deck(b)])


static func deck_crew(ck: String) -> Dictionary:
	return DECK_CREWS.get(ck, DECK_CREWS["navy"])


static func is_fire(i: int) -> bool:
	return stat(i, "fire") != 0


## (R1) A war galley: rowed, no guns (her fight is the missiles, the ram and
## the boarding). Not a native dugout ("canoe": the war canoe, the piragua,
## the great canoe and the fire canoe fight as the war canoe always did).
static func is_galley(i: int) -> bool:
	return stat(i, "oars") != 0 and stat(i, "guns") == 0 and stat(i, "canoe") == 0


## Masts of a sailing row (the deck melee's cells, the drawing): 0 rowed.
static func masts(i: int) -> int:
	if stat(i, "oars") != 0:
		return 0
	var m := stat(i, "masts")
	return m if m > 0 else 3


static func index_of(key: String) -> int:
	for i in ROWS.size():
		if str(ROWS[i]["key"]) == key:
			return i
	return -1


static func row(i: int) -> Dictionary:
	return ROWS[clampi(i, 0, ROWS.size() - 1)]


static func stat(i: int, k: String) -> int:
	return int(row(i).get(k, 0))


static func name_of(i: int) -> String:
	return str(row(i)["name"])
