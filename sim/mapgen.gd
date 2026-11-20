extends RefCounted
## Battle map features beyond height (integers only, own RNG): woods on any
## map, and the settlement of a city map (buildings, walls, towers, gates,
## stairs, streets, plaza, a citadel, a ditch, the sea, orchards and fields,
## a navigation graph for unit paths). Built once at setup from the
## scenario's terrain dictionary, so both lockstep peers build the identical
## map; nothing is transmitted.
##
## Terrain dictionary keys read here (all ints / arrays of ints):
##   kind     terrain kind (sim/terrain.gd K_*): with the city seed it gives
##            the settlement's site (plain, hill, spur)
##   forest   woods coverage 0-100 (region data; 0 = none): blobs of trees
##            whose edges follow the height, never across the deployment
##            zones' centres
##   woods    hand-placed rectangles of trees [x_m, y_m, half_w_m, half_h_m,
##            density 1-3] (tests, set pieces)
##   ground   ground palette (view only; see PALETTES)
##   blocks   hand-placed buildings [x0, y0, x1, y1] (m) on a map without a
##            city (tests, set pieces: streets); the area round them counts
##            as a settlement's streets (V_URBAN) within `urban` rectangles
##   city     settlement: see city_params() (seed, level 0 village / 1 town /
##            2 city, walls 0-3, bld, def, plan, coast and view-only style)
##   rocks    [[x, y, r, h_dm], ...] (m; field maps without a river): rock
##            outcrops placed by hand (tests, set pieces: C_ROCK cells, the
##            view's outcrop records and the graph round them, as the
##            generated ones; h_dm their height in decimetres, 0: 10 + 6 r)
##   landforms 1 (default) / 0: cliffs, rock outcrops and woods that follow
##            the land (sim/landforms.gd) on generated hilly ground (rolling,
##            ridge, valley, hill, slope; never on sym maps), and settlements
##            shaped by their ground (shape_of); 0 gives the maps as they
##            were before slice 2d (tests, set pieces)
##
## Grids (final frame, row-major, index = row * width + col):
##   veg  4 m cells: bits 0-1 tree density 0-3, V_URBAN inside a settlement,
##        V_FIELD farm field, V_ROAD street, V_PLAZA, V_WATER sea, V_DITCH
##        (the last five are view only: the rules read obs)
##   obs  2 m cells: C_* kind (building, wall body, walkway, tower, ditch,
##        water, stair, gate g, rock, cliff)
##   land view data of the landforms (cliff lines, outcrops; final frame),
##        copied to BattleSim.map_info["land"] for game/land_layer.gd
##
## A city is generated in a canonical frame (defenders at the top, the main
## gate facing the attackers at the bottom, the sea, if any, behind the
## city at the top), relative to its own centre, so a city looks the same
## whatever the field size; if the defenders are sim side 0 (the bottom)
## everything is turned 180 degrees at the end.
##
## Plans (by the founder's culture; geometry fixed per settlement):
##   castrum  rectangle, square corners or rounded, square corner and
##            interval towers, gates at the ends of two main streets that
##            cross at the forum, a regular grid of square blocks
##   polis    irregular outline, agora off the centre, two street grids at
##            an angle (wedge-shaped blocks where they meet), a walled
##            acropolis on a knoll at a back corner
##   punic    thick wall, close square towers on the land side, two land
##            gates, dense small blocks, a walled citadel (Byrsa) inland
##   oppidum  oval / kidney outline on a rise, the main gate at the end of an
##            offset funnel in the wall, round houses in clusters on lanes,
##            villages and towns with gardens, pens and orchards inside
##   ring     the original round ring (default without a plan)
## Sites: plain (level, open; ditch at walls 3; a straight approach road
## with orchards), hill (a rise, gentle on the gate side), spur (a tongue of
## high ground, steep on three sides, a neck to the main gate; other gates
## are posterns), each optionally on the coast (sea behind, a sea wall with
## a sea gate and a mole that are scenery only).

const FM := preload("res://sim/fixed_math.gd")
const Land := preload("res://sim/landforms.gd")
const FT := preload("res://sim/fort_traces.gd")

const M := 1024

# 2 m obstacle cells.
const C_OPEN := 0
const C_BUILDING := 1
const C_WALL := 2      # wall body: outer parapet and inner face
const C_WALK := 3      # wall walkway (only units on the wall stand here)
const C_TOWER := 4
const C_DITCH := 5     # ditch: foot cross it slowly; horses and engines cannot
const C_WATER := 6     # the sea: nobody
const C_STAIR := 7     # stair in the wall's inner face by a tower: walkway <-> street
const C_GATE := 8      # + gate index (8..12; is_gate())
const C_ROCK := 30     # rock outcrop (landforms, sim/landforms.gd): nobody; missiles pass over (cover in 2b)
const C_CLIFF := 31    # cliff face: nobody; missiles pass over (sight in 2b)
const C_RUBBLE := 32   # a breached wall stretch's or a fallen building's cells (set by the battle sim, never by the generator): ground, slow, low cover
const C_PALI := 33     # a fortified camp's palisade (set by the battle sim from the scenario's camp, never by the generator): nobody; shots pass over it

# Passability bits (BattleSim.nav).
const NAV_GROUND := 1
const NAV_WALL := 2
const NAV_DITCH := 4

# 4 m vegetation cells.
const V_DENS := 3
const V_URBAN := 4
const V_FIELD := 8
const V_ROAD := 16
const V_PLAZA := 32
const V_WATER := 64
const V_DITCH := 128

## Ground palettes (view: battle ground and campaign map tint), by index.
const PAL_PLAIN := 0   # the original green-grey look (sandbox default)
const PAL_ARID := 1    # Africa, south-east Iberia: ochre, olive scrub
const PAL_DRY := 2     # Greece, southern Italy, the islands: straw, olives
const PAL_GREEN := 3   # Gaul, northern Italy, Atlantic Iberia: oak, pine
const PAL_ROCKY := 4   # mountains: grey-brown, pine
const PALETTE_NAMES: Array[String] = ["Plain", "Arid", "Dry", "Green", "Rocky"]
## Typical woods coverage per palette (sandbox ground choice).
const PALETTE_FOREST: Array[int] = [0, 8, 18, 38, 26]

# Settlement geometry (metres).
const R_LEVEL: Array[int] = [60, 85, 115]          # footprint radius by level
const WALL_T: Array[int] = [0, 8, 10, 12]          # wall thickness by wall level (punic +2)
const WALL_P: Array[int] = [0, 2, 2, 4]            # outer parapet thickness
const WALK_W := 4                       # walkway width
const WALL_H: Array[int] = [0, 5, 7, 9]            # walkway height above the ground
const GATE_HW := 4                      # gate opening half width
const POSTERN_HW := 2                   # postern (spur sites' side gates) half width
const PLAZA_HS: Array[int] = [12, 16, 22]          # plaza half size by level
const CAPTURE_EXTRA := 6                # capture zone = plaza half size + this
const CITY_TOP := 70                    # canonical: top edge to the footprint
const APPROACH := 150                   # main gate (outer face) to the attackers' front
const RING_W := 6                       # ring road inside the walls
const BUILT_PCT: Array[int] = [62, 76, 88]         # lots with a building by level
const BUILD_H: Array[int] = [4, 5, 6]              # building height (line of fire)
const GATE_HP: Array[int] = [0, 1800, 2700, 3800]  # gate hit points by wall level
const EXT := 170                        # block grid extent from the centre
const EDGE_MAX := 48                    # nav graph edges at most this long
const FIELD_STEP := 48                  # field maps with landforms: graph lattice step (m)
const NODE_STEP := 30                   # ring nodes every this many metres
const STAIR_IN := 3                     # a stair this far in from each end of a walkway stretch
const STAIR_HW := 2                     # ... this wide either side
const DITCH_GAP := 10                   # ditch starts this far beyond the towers' reach
const DITCH_W := 6                      # ditch width
const CAUSEWAY_HW := 4                  # causeway half width beyond a gate's opening
const CASTRUM_WIDEN := 2                # castrum insula streets this much wider (insulae this much smaller)
const CIT_N := 6                        # citadel wall: corners

## River crossings (scenario "river": {id, kind, seed, bank}; field maps
## only; docs/DESIGN.md "River crossings"). One river across the field
## between the two deployment edges, generated in a canonical frame (the
## far bank, held by sim side `bank`, at the top) from the crossing's own
## seed, then turned 180 degrees when side 0 holds it. Numbers chosen once:
const RIV_HW: Array[int] = [10, 20]     # half width (m): the river 20-40 m wide
const RIV_A1: Array[int] = [8, 18]      # main meander amplitude (m) ...
const RIV_L1: Array[int] = [320, 480]   # ... and wavelength (m); its bend toward the far bank at the crossing
const RIV_A2: Array[int] = [2, 5]       # small wiggle amplitude (m) ...
const RIV_L2: Array[int] = [100, 160]   # ... and wavelength
const RIV_OFF := 40                     # crossing within this of the field's centre line (x, m)
const FORD_W: Array[int] = [12, 20]     # ford width (m, even)
const BRIDGE_W := 6                     # bridge width (m): one unit wide
const RIV_DEPTH := 2                    # river bed / ford below the plain (m) ...
const RIV_BANK := 16                    # ... rising to it over this from the water (max grade ~19 %)
const RISE_H: Array[int] = [3, 6]       # a low rise on each bank (m high) ...
const RISE_R: Array[int] = [45, 70]     # ... radius (m) ...
const RISE_BACK: Array[int] = [45, 80]  # ... its top this far back from the water
const RIV_CLEAR := 6                    # no trees within this of the water
const RIV_ROW := 14                     # nav nodes along each bank this far from the water ...
const RIV_STEP := 30                    # ... this far apart
const RIV_MOUTH := 5                    # crossing mouth nodes this far beyond the water
# River cells (the "rv" grid, 2 m like obs).
const R_LAND := 0
const R_WATER := 1
const R_FORD := 2
const R_BRIDGE := 3

## Walkway segment entries ("segs"): SEG_LEN ints: x0, y0, x1, y1 (walkway
## centre line), outward direction, then for each end (start, end) the
## walkway point E, the stair point S (in the wall's inner face) and its
## foot D (the street inside), and flags.
const SEG_LEN := 18
const SEG_SEA := 1     # faces the sea
const SEG_CIT := 2     # on the citadel's wall

# Building kinds (view: roofs) and shapes.
const B_HOUSE := 0
const B_TEMPLE := 1    # the owner's shrine on the plaza
const B_MARKET := 2
const B_BARRACKS := 3
const B_STABLES := 4
const B_WORKSHOP := 5
const B_RANGE := 6
const SH_RECT := 0     # [x0, y0, x1, y1, kind, style, 0]
const SH_QUAD := 1     # ... + 4 corners x, y
const SH_ROUND := 2    # ... + centre x, y, radius

const K_FLAT := 0
const K_ROLLING := 1
const K_HILL := 4
const K_RIDGE := 2

## Founding cultures (campaign region data; a settlement's wall plan is its
## founder's) and the cultures whose style the view uses for buildings and
## shrines (the current owner's, or whoever built a building).
const CUL_LATIN := 0
const CUL_GREEK := 1
const CUL_PUNIC := 2
const CUL_CELTIC := 3
const CULTURE_NAMES: Array[String] = ["Latin", "Greek", "Punic", "Celtic"]
const CULTURE_ADJ: Array[String] = ["Roman", "Greek", "Punic", "Celtic"]
## Wall plans (city key "plan"): one per founding culture, plus the original
## round ring (the default when a scenario gives none: sandbox tests and
## older scenarios keep their maps).
const PLAN_CASTRUM := 0   # latin: rectangle, four gates, forum, grid
const PLAN_POLIS := 1     # greek: irregular, off-centre agora, wedge blocks, acropolis
const PLAN_PUNIC := 2     # punic: thick wall, close square towers, two land gates, citadel
const PLAN_OPPIDUM := 3   # celtic: oval on a rise, re-entrant main gate, round houses
const PLAN_RING := 4      # the original ring (no culture)
const PLAN_NAMES: Array[String] = ["Castrum", "Polis", "Punic", "Oppidum", "Ring"]
## Sites (derived from the region's terrain kind and the city seed).
const SITE_PLAIN := 0
const SITE_HILL := 1
const SITE_SPUR := 2
const SITE_NAMES: Array[String] = ["plain", "hill", "spur"]

static var _cache_key := ""
static var _cache: Dictionary = {}


# ------------------------------------------------------------------- rng ---

## Cell kind k is a gate's (C_GATE + its index).
static func is_gate(k: int) -> bool:
	return k >= C_GATE and k < C_ROCK


## Cell kind k is a landform's (rock or cliff).
static func is_land(k: int) -> bool:
	return k == C_ROCK or k == C_CLIFF


static func _rng(seed_v: int) -> PackedInt32Array:
	var s := PackedInt32Array([((seed_v & 0x7FFFFFFF) * 69069 + 0x1F2E3D4C) & 0x7FFFFFFF])
	if s[0] == 0:
		s[0] = 0x13579BD
	return s


static func _r(rng: PackedInt32Array, n: int) -> int:
	var x := rng[0]
	x ^= (x << 13) & 0x7FFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0x7FFFFFFF
	x &= 0x7FFFFFFF
	if x == 0:
		x = 0x13579BD
	rng[0] = x
	return x % maxi(n, 1)


static func _rr(rng: PackedInt32Array, lo: int, hi: int) -> int:
	return lo + _r(rng, hi - lo + 1)


# ------------------------------------------------------------ frame -------

## City parameters with defaults filled in. Geometry: seed, level, walls,
## bld (building chains present), def (defending sim side), plan (PLAN_*;
## default the original ring), coast (1: the sea behind the city). View
## only (copied into the layout, never read by the rules): owner (culture
## of the current owner, -1 = the founder's), founder (culture), banner
## (campaign faction index for banner colours; -1 independent, -2 none:
## the view uses the side colours), bstyle (culture that built each entry
## of bld), hstyle (culture of the houses that appeared at settlement
## level 0, 1, 2).
static func city_params(c: Dictionary) -> Dictionary:
	var bld: Array = []
	for b in c.get("bld", []):
		bld.append(int(b))
	var plan := clampi(int(c.get("plan", PLAN_RING)), 0, PLAN_RING)
	var founder := int(c.get("founder", plan if plan < PLAN_RING else CUL_LATIN))
	var bstyle: Array = []
	var bs: Array = c.get("bstyle", [])
	for k in bld.size():
		bstyle.append(int(bs[k]) if k < bs.size() else founder)
	var hstyle: Array = []
	var hs: Array = c.get("hstyle", [])
	for k in 3:
		hstyle.append(int(hs[k]) if k < hs.size() else founder)
	var owner := int(c.get("owner", -1))
	var out := {"seed": int(c.get("seed", 1)), "level": clampi(int(c.get("level", 1)), 0, 2),
		"walls": clampi(int(c.get("walls", 0)), 0, 3), "bld": bld, "def": int(c.get("def", 1)),
		"plan": plan, "coast": 1 if int(c.get("coast", 0)) != 0 else 0, "founder": founder,
		"owner": owner if owner >= 0 else founder, "banner": int(c.get("banner", -2)),
		"bstyle": bstyle, "hstyle": hstyle}
	if c.has("towers"):
		out["towers"] = int(c["towers"])  # (read by the sim: 0 = no tower engines; not the map's)
	if int(c.get("west", 0)) != 0:
		out["west"] = 1  # (the West pack: an open town, phase W; is_west)
	if int(c.get("wring", 0)) != 0:
		out["wring"] = 1  # (a ring village with the West's buildings: _wr_fill; the native lesson only)
	if c.get("tp") is Dictionary and int((c["tp"] as Dictionary).get("v", 0)) == 1:
		out["tp"] = c["tp"]  # (a campaign town's shared plan: the map is built from it, tp_geom)
	return out


## Site of a settlement: SITE_* from the region's terrain kind (rolling
## country: a plain or a gentle hill by the seed; valleys: a plain).
static func site_of(kind: int, seed_v: int) -> int:
	if kind == K_HILL:
		return SITE_HILL
	if kind == K_RIDGE:
		return SITE_SPUR
	if kind == K_ROLLING:
		return SITE_HILL if ((seed_v >> 4) & 1) != 0 else SITE_PLAIN
	return SITE_PLAIN


## "Greek city on a coastal hill" (the campaign preview's caption).
static func describe(plan: int, level: int, kind: int, seed_v: int, coast: int) -> String:
	var who: String = CULTURE_NAMES[plan] if plan < PLAN_RING else "Walled"
	var what: String = ["village", "town", "city"][clampi(level, 0, 2)]
	var site := site_of(kind, seed_v) if plan < PLAN_RING else SITE_PLAIN
	var where := ""
	if site == SITE_PLAIN:
		where = "by the sea" if coast != 0 else "on open ground"
	elif site == SITE_HILL:
		where = "on a coastal hill" if coast != 0 else "on a hill"
	else:
		where = "on a spur over the sea" if coast != 0 else "on a spur"
	if plan == PLAN_RING:
		return "%s %s" % [who, what]
	return "%s %s %s" % [who, what, where]


## Canonical centre and radius of a city on a field w_m x h_m metres.
static func city_frame(c: Dictionary, w_m: int, _h_m: int) -> Vector3i:
	var p := city_params(c)
	var g := tp_geom(p)
	if not g.is_empty():
		# (A town plan: the plaza; the outline's top at the generated maps' top.)
		if is_west(p):
			return Vector3i((w_m / 2) & ~1, W_TOP + int(g["up"]), (int(g["up"]) + int(g["down"])) / 2)
		return Vector3i((w_m / 2) & ~1, CITY_TOP + int(g["up"]), R_LEVEL[int(p["level"])])
	if is_west(p):
		# (A West open town: the band's middle and half its depth.)
		var lv: int = p["level"]
		return Vector3i((w_m / 2) & ~1, W_TOP + W_D[lv] / 2, W_D[lv] / 2)
	var r0: int = R_LEVEL[int(p["level"])]
	var cx := (w_m / 2) & ~1
	var cy := (CITY_TOP + r0 * 112 / 100) & ~1
	return Vector3i(cx, cy, r0)


## Field size (metres, multiples of 4) a city needs around it, given the
## attackers' deployment depth and frontage (metres).
static func city_field(c: Dictionary, att_width_m: int, att_depth_m: int) -> Vector2i:
	var p := city_params(c)
	var g := tp_geom(p)
	if not g.is_empty():
		# A town plan: its outline with room round it, the approach and the attackers below.
		var lv2: int = p["level"]
		var span := 2 * maxi(-int(g["x0"]), int(g["x1"]))
		if is_west(p):
			var ww2 := (maxi(maxi(W_FW[lv2], span + 240), att_width_m + 80) + 3) / 4 * 4
			var hh2 := (W_TOP + int(g["up"]) + int(g["down"]) + W_APPROACH + att_depth_m + 40 + 3) / 4 * 4
			return Vector2i(ww2, hh2)
		var ww3 := (maxi(span + 300, att_width_m + 160) + 3) / 4 * 4
		var hh3 := (CITY_TOP + int(g["up"]) + int(g["down"]) + WALL_T[int(p["walls"])] / 2 + APPROACH + att_depth_m + 40 + 3) / 4 * 4
		return Vector2i(ww3, hh3)
	if is_west(p):
		# A West open town: the band the field's width across (the town is
		# the same whatever the armies), the approach and the attackers below.
		var lv: int = p["level"]
		var ww := (maxi(W_FW[lv], att_width_m + 80) + 3) / 4 * 4
		var hh := (W_TOP + W_D[lv] + W_APPROACH + att_depth_m + 40 + 3) / 4 * 4
		return Vector2i(ww, hh)
	var r0: int = R_LEVEL[int(p["level"])]
	var rmax := r0 * 112 / 100
	var w := maxi(2 * rmax + 2 * 150, att_width_m + 160)
	var cy := CITY_TOP + rmax
	var h := cy + rmax + WALL_T[int(p["walls"])] / 2 + APPROACH + att_depth_m + 40
	w = (w + 3) / 4 * 4
	h = (h + 3) / 4 * 4
	return Vector2i(w, h)


## The coast behind a coastal city (canonical frame): [y0 at the centre,
## slope per mille, centre x, half width of the straight shore along the
## city, bend per mille beyond it, two waves (amplitude, phase), centre y].
static func coast_params(c: Dictionary, w_m: int) -> PackedInt32Array:
	var p := city_params(c)
	var fr := city_frame(p, w_m, 0)
	var rng := _rng(int(p["seed"]) * 13 + 101)
	var r0 := fr.z
	var y0 := fr.y - r0 * _rr(rng, 42, 56) / 100
	var slope := _rr(rng, -50, 50)
	var flat := r0 * 112 / 100 + 30
	var bend := _rr(rng, -300, 300)
	var a1 := _rr(rng, 3, 8)
	var p1 := _r(rng, 1024)
	var a2 := _rr(rng, 2, 4)
	var p2 := _r(rng, 1024)
	return PackedInt32Array([y0, slope, fr.x, flat, bend, a1, p1, a2, p2, fr.y])


## Canonical y (metres) of the shoreline at x: the sea lies above it.
static func shore_y(cp: PackedInt32Array, x: int) -> int:
	if cp.size() > 13 and cp[10] == TP_TAG:
		# (A plan town's shore: its table, with the seed's waves on it.)
		var stp := cp[12]
		var nt := cp.size() - 13
		var fx := clampi(x - cp[11], 0, (nt - 1) * stp)
		var i := fx / stp
		var yt := cp[13 + i] if i >= nt - 1 else cp[13 + i] + (cp[14 + i] - cp[13 + i]) * (fx - i * stp) / stp
		var wv := (cp[5] * FM.sin_a((cp[6] + x * 1024 / 150) & 1023) + cp[7] * FM.sin_a((cp[8] + x * 1024 / 60) & 1023)) / FM.TRIG_ONE
		return maxi(yt + wv, 20)
	var y := cp[0] + cp[1] * (x - cp[2]) / 1000
	var ex := maxi(absi(x - cp[2]) - cp[3], 0)
	if ex > 0:
		var ramp := mini(ex, 40)
		var wave := cp[5] * FM.sin_a((cp[6] + ex * 1024 / 150) & 1023) \
			+ cp[7] * FM.sin_a((cp[8] + ex * 1024 / 60) & 1023)
		y += ex * cp[4] / 1000 + wave * ramp / 40 / FM.TRIG_ONE
	return maxi(y, 20)


# ------------------------------------------------------------- build ------

## Every feature of a battle map. `hgt` is sim/terrain.gd's build() result
## for the same map (in the canonical frame for a city: this turns its
## heights round with everything else when the defenders are side 0).
static func build(terr: Dictionary, battle_seed: int, w_m: int, h_m: int, hgt: Dictionary) -> Dictionary:
	var vw := (w_m + 3) / 4
	var vh := (h_m + 3) / 4
	var veg := PackedByteArray()
	veg.resize(vw * vh)
	veg.fill(0)
	var out := {"veg_on": 0, "obs_on": 0, "city_on": 0, "vw": vw, "vh": vh, "veg": veg,
		"ow": 0, "oh": 0, "obs": PackedByteArray(), "palette": int(terr.get("ground", PAL_PLAIN)),
		"forest": int(terr.get("forest", 0))}
	var dens := clampi(int(terr.get("forest", 0)), 0, 100)
	var woods: Array = terr.get("woods", [])
	var blocks: Array = terr.get("blocks", [])
	var has_city: bool = terr.has("city") and terr["city"] is Dictionary
	var rg := {}
	if not has_city and terr.get("river") is Dictionary:
		rg = river_geom(terr["river"], w_m, h_m)
	# Landforms (slice 2d): cliffs, outcrops and woods that follow the land,
	# on generated hilly ground (not on symmetric test maps; "landforms": 0
	# turns them off and gives the maps as they were before).
	var lkind := int(hgt.get("kind", terr.get("kind", K_FLAT)))
	var land_ok := int(terr.get("landforms", 1)) != 0 and int(hgt.get("on", 0)) != 0 \
		and int(terr.get("sym", 0)) == 0 and lkind >= K_ROLLING and lkind <= 5
	var trocks: Array = terr.get("rocks", [])
	if dens <= 0 and woods.is_empty() and not has_city and blocks.is_empty() and rg.is_empty() and not land_ok \
			and trocks.is_empty():
		return out
	var tseed := int(terr.get("seed", -1))
	if tseed < 0:
		tseed = battle_seed
	if not rg.is_empty():
		tseed = int(rg["seed"])  # a crossing's woods are its own (frozen)
	var key := "%s|%d|%d|%d|%d" % [str(terr), tseed, w_m, h_m, int(hgt.get("on", 0))]
	if key == _cache_key and not _cache.is_empty():
		var hit := _cache.duplicate()
		hit["veg"] = (_cache["veg"] as PackedByteArray).duplicate()
		hit["obs"] = (_cache["obs"] as PackedByteArray).duplicate()
		if _cache.has("rv"):
			hit["rv"] = (_cache["rv"] as PackedByteArray).duplicate()
		if _cache.has("h_flipped"):
			hgt["h"] = (_cache["h_flipped"] as PackedInt32Array).duplicate()
		return hit
	var excl: Array = []  # rectangles [x0, y0, x1, y1] (m) kept free of woods
	var city := {}
	var land := {}
	var pal := int(terr.get("ground", PAL_PLAIN))
	if has_city:
		var cpar := city_params(terr["city"])
		if is_west(cpar):
			city = _city_west(cpar, int(terr.get("kind", K_FLAT)), w_m, h_m, out, excl, hgt, land_ok, pal)
		else:
			city = _city(cpar, int(terr.get("kind", K_FLAT)), w_m, h_m, out, excl,
				hgt if land_ok else {}, pal)
		land = out.get("land_raw", {})
		out.erase("land_raw")
	else:
		# Field battle: the centre of both deployment zones stays clear.
		# (The fifth element marks the clearing as organic: a rounded, wobbling edge, `_clear_organic`.)
		excl.append([w_m * 15 / 100, h_m / 2 + 72, w_m * 85 / 100, h_m / 2 + 190, 1])
		excl.append([w_m * 15 / 100, h_m / 2 - 190, w_m * 85 / 100, h_m / 2 - 72, 1])
	var rcells: Array = []
	if not rg.is_empty():
		rcells = _river_cells(rg, w_m, h_m)
	if land_ok and not has_city:
		var lctx := {"w_m": w_m, "h_m": h_m, "kind": lkind, "pal": pal, "seed": tseed * 13 + 7, "hgt": hgt,
			"excl": excl, "ref": Vector2i(w_m / 2, h_m / 2 + 130)}
		if not rg.is_empty():
			lctx["river"] = rg
			lctx["obs"] = rcells[0]
		land = Land.place(lctx)
	if not has_city and rg.is_empty() and not trocks.is_empty():
		land = _hand_rocks(land, trocks, w_m, h_m)
	var lcells: PackedByteArray = land.get("cells", PackedByteArray())
	if has_city and not land.is_empty():
		lcells = out["obs"]  # (the landforms are in the settlement's grid already)
	if dens > 0:
		var ox := 0
		var oy := 0
		var bw := w_m
		var bh := h_m
		if has_city:
			# Woods placed relative to the city, so they do not move with the
			# field size.
			ox = int(city["cx"]) - 300
			oy = int(city["cy"]) - 260
			bw = 600
			bh = 640
		elif not rg.is_empty():
			# A crossing: round the field's centre (canonical frame).
			ox = w_m / 2 - 320
			oy = h_m / 2 - 300
			bw = 640
			bh = 600
		_forest(veg, vw, vh, dens, tseed * 31 + 7, hgt, ox, oy, bw, bh, excl, int(terr.get("sym", 0)),
			land_ok, lcells, w_m / 2, h_m / 2, rg, not has_city)
	for wd in woods:
		var a: Array = wd
		_veg_rect(veg, vw, vh, int(a[0]) - int(a[2]), int(a[1]) - int(a[3]), int(a[0]) + int(a[2]),
			int(a[1]) + int(a[3]), clampi(int(a[4]), 0, 3))
	if has_city:
		_city_post(city, veg, vw, vh)
	if lcells.size() == (w_m / 2) * (h_m / 2) and int(land.get("n", 0)) > 0:
		# No trees on the rocks, nor on a cliff's face (4 m round it).
		var low := w_m / 2
		for c in lcells.size():
			var kc := lcells[c]
			if not is_land(kc):
				continue
			var vi := (c % low) / 2
			var vj := (c / low) / 2
			var rr := 1 if kc == C_CLIFF else 0
			for dj in range(-rr, rr + 1):
				for di in range(-rr, rr + 1):
					var ii := vi + di
					var jj := vj + dj
					if ii >= 0 and jj >= 0 and ii < vw and jj < vh:
						veg[jj * vw + ii] &= ~V_DENS
	if not has_city and not blocks.is_empty():
		var ow := w_m / 2
		var oh := h_m / 2
		var obs := PackedByteArray()
		obs.resize(ow * oh)
		obs.fill(C_OPEN)
		for b in blocks:
			var a: Array = b
			_set_rect(obs, ow, oh, a[0], a[1], a[2], a[3], C_BUILDING)
		for ur in terr.get("urban", []):
			var a2: Array = ur
			for j in range(maxi(int(a2[1]) / 4, 0), mini(int(a2[3]) / 4 + 1, vh)):
				for i in range(maxi(int(a2[0]) / 4, 0), mini(int(a2[2]) / 4 + 1, vw)):
					veg[j * vw + i] |= V_URBAN
		out["obs"] = obs
		out["ow"] = ow
		out["oh"] = oh
		out["obs_on"] = 1
	var lnodes: PackedInt32Array = land.get("nodes", PackedInt32Array())
	if not rg.is_empty():
		_river(out, rg, veg, vw, vh, hgt, w_m, h_m, rcells, lcells if not has_city else PackedByteArray(), lnodes)
	elif not has_city and int(land.get("n", 0)) > 0:
		# Landforms on a field map: the obstacle grid and a graph round them.
		var ow2 := w_m / 2
		var oh2 := h_m / 2
		var obs2: PackedByteArray = out["obs"]
		if obs2.size() != ow2 * oh2:
			obs2 = PackedByteArray()
			obs2.resize(ow2 * oh2)
			obs2.fill(C_OPEN)
		for c in lcells.size():
			if lcells[c] != 0 and obs2[c] == C_OPEN:
				obs2[c] = lcells[c]
		out["obs"] = obs2
		out["ow"] = ow2
		out["oh"] = oh2
		out["obs_on"] = 1
		out["nav"] = _field_nav(obs2, ow2, oh2, w_m, h_m, lnodes)
	if not land.is_empty():
		out["land"] = {"cliffs": land.get("cliffs", []), "rocks": land.get("rocks", [])}
		if not rg.is_empty() and int(rg["flip"]) != 0:
			_flip_land(out["land"], w_m, h_m)
	for k in veg.size():
		if (veg[k] & V_DENS) != 0:
			out["veg_on"] = 1
			break
	if has_city and int(city["def"]) == 0:
		_flip_all(out, hgt, w_m, h_m)
	var flipped := (has_city and int(city["def"]) == 0) or (not rg.is_empty() and int(rg["flip"]) != 0)
	_cache_key = key
	_cache = out.duplicate()
	_cache["veg"] = (out["veg"] as PackedByteArray).duplicate()
	_cache["obs"] = (out["obs"] as PackedByteArray).duplicate()
	if out.has("rv"):
		_cache["rv"] = (out["rv"] as PackedByteArray).duplicate()
	if flipped:
		_cache["h_flipped"] = (hgt["h"] as PackedInt32Array).duplicate()
	return out


## Turn the landforms' view data 180 degrees (x -> w - x, y -> h - y).
## Terrain key "rocks" (tests, set pieces): outcrops by hand, [x, y, r, h_dm]
## in metres (h_dm 0: 10 + 6 r), added to the landforms `land` (or a new
## one): C_ROCK cells (2 m grid), the view's outcrop records and graph
## nodes 5 m round each (as sim/landforms.gd makes them).
static func _hand_rocks(land: Dictionary, rocks: Array, w_m: int, h_m: int) -> Dictionary:
	var ow := w_m / 2
	var oh := h_m / 2
	var out := land.duplicate()
	var cells: PackedByteArray = out.get("cells", PackedByteArray())
	if cells.size() != ow * oh:
		cells = PackedByteArray()
		cells.resize(ow * oh)
		cells.fill(0)
	var recs: Array = (out.get("rocks", []) as Array).duplicate()
	var nodes: PackedInt32Array = (out.get("nodes", PackedInt32Array()) as PackedInt32Array).duplicate()
	var n := int(out.get("n", 0))
	for rk in rocks:
		var a: Array = rk
		var x := int(a[0])
		var y := int(a[1])
		var r := maxi(int(a[2]), 1)
		var hd := int(a[3]) if a.size() > 3 and int(a[3]) > 0 else 10 + 6 * r
		var cx := x * 100
		var cy := y * 100
		var rr := r * 100 + 50  # (a 1 m rock on whole metres still takes the cells round it)
		for j in range(maxi((cy - rr) / 200, 0), mini((cy + rr) / 200, oh - 1) + 1):
			for i in range(maxi((cx - rr) / 200, 0), mini((cx + rr) / 200, ow - 1) + 1):
				var dx := i * 200 + 100 - cx
				var dy := j * 200 + 100 - cy
				if dx * dx + dy * dy <= rr * rr and cells[j * ow + i] == 0:
					cells[j * ow + i] = C_ROCK
					n += 1
		recs.append([(x * 7919 + y * 104729) & 0x7FFF, hd, x, y, r])
		for k in 8:
			var ang := k * 128
			nodes.append(clampi(x + FM.cos_a(ang) * (r + 5) / FM.TRIG_ONE, 2, w_m - 2))
			nodes.append(clampi(y + FM.sin_a(ang) * (r + 5) / FM.TRIG_ONE, 2, h_m - 2))
	out["cells"] = cells
	out["rocks"] = recs
	out["nodes"] = nodes
	out["n"] = n
	if not out.has("cliffs"):
		out["cliffs"] = []
	return out


static func _flip_land(ld: Dictionary, w_m: int, h_m: int) -> void:
	for c in ld["cliffs"]:
		var cl: Dictionary = c
		var pts: PackedInt32Array = cl["p"]
		for q in pts.size() / 2:
			pts[q * 2] = w_m * 100 - pts[q * 2]
			pts[q * 2 + 1] = h_m * 100 - pts[q * 2 + 1]
		cl["p"] = pts
		var dn: PackedInt32Array = cl["dn"]
		for q in dn.size():
			dn[q] = (dn[q] + 512) & 1023
		cl["dn"] = dn
	for r in ld["rocks"]:
		var a: Array = r
		for q in (a.size() - 2) / 3:
			a[2 + q * 3] = w_m - int(a[2 + q * 3])
			a[3 + q * 3] = h_m - int(a[3 + q * 3])


## Street graph on a field map with landforms (final frame): a lattice of
## nodes FIELD_STEP apart on open ground and the nodes round each landform,
## joined by clear 3 m lines up to EDGE_MAX long (pieces joined).
static func _field_nav(obs: PackedByteArray, ow: int, oh: int, w_m: int, h_m: int,
		extra: PackedInt32Array) -> Dictionary:
	var nxs := PackedInt32Array()
	var nys := PackedInt32Array()
	var y := FIELD_STEP / 2
	while y < h_m - 4:
		var x := FIELD_STEP / 2
		while x < w_m - 4:
			_add_node(obs, ow, oh, w_m, h_m, nxs, nys, x, y)
			x += FIELD_STEP
		y += FIELD_STEP
	for q in extra.size() / 2:
		_add_node(obs, ow, oh, w_m, h_m, nxs, nys, extra[q * 2], extra[q * 2 + 1])
	var ng := PackedInt32Array()
	ng.resize(nxs.size())
	ng.fill(-1)
	return _graph(obs, ow, oh, nxs, nys, ng)


## A graph node at (x, y) (m) if that is open ground inside the field and
## no node is within 4 m (else nothing).
static func _add_node(obs: PackedByteArray, ow: int, oh: int, w_m: int, h_m: int, nxs: PackedInt32Array,
		nys: PackedInt32Array, x: int, y: int) -> void:
	if x < 4 or y < 4 or x > w_m - 4 or y > h_m - 4:
		return
	if obs[mini(y / 2, oh - 1) * ow + mini(x / 2, ow - 1)] != C_OPEN:
		return
	for q in nxs.size():
		if absi(nxs[q] - x) < 4 and absi(nys[q] - y) < 4:
			return
	nxs.append(x)
	nys.append(y)


## Edges between the nodes (clear 3 m lines up to EDGE_MAX), pieces joined;
## the graph as the sim loads it.
static func _graph(obs: PackedByteArray, ow: int, oh: int, nxs: PackedInt32Array, nys: PackedInt32Array,
		ng: PackedInt32Array) -> Dictionary:
	var n := nxs.size()
	var adj: Array = []
	for a in n:
		adj.append([])
	for a in n:
		for b in range(a + 1, n):
			var dx := nxs[b] - nxs[a]
			var dy := nys[b] - nys[a]
			if absi(dx) > EDGE_MAX or absi(dy) > EDGE_MAX:
				continue
			var l2 := dx * dx + dy * dy
			if l2 > EDGE_MAX * EDGE_MAX or not _clear_fat(obs, ow, oh, nxs[a], nys[a], nxs[b], nys[b], -1):
				continue
			var wgt := FM.isqrt(l2 * 64)
			(adj[a] as Array).append([b, wgt])
			(adj[b] as Array).append([a, wgt])
	if n > 0:
		_join_components(obs, ow, oh, nxs, nys, ng, adj)
	var e0 := PackedInt32Array()
	var to := PackedInt32Array()
	var ww := PackedInt32Array()
	for a in n:
		e0.append(to.size())
		for e in adj[a]:
			to.append(int(e[0]))
			ww.append(int(e[1]))
	e0.append(to.size())
	return {"x": nxs, "y": nys, "gate": ng, "e0": e0, "to": to, "w": ww}


## Set every 4 m cell whose centre lies in [x0, x1) x [y0, y1) (m) to tree
## density d (keeping the other bits).
static func _veg_rect(veg: PackedByteArray, vw: int, vh: int, x0: int, y0: int, x1: int, y1: int,
		d: int) -> void:
	for j in range(maxi((y0 - 2 + 3) / 4, 0), mini((y1 - 2 + 3) / 4, vh)):
		for i in range(maxi((x0 - 2 + 3) / 4, 0), mini((x1 - 2 + 3) / 4, vw)):
			var k := j * vw + i
			veg[k] = (veg[k] & ~V_DENS) | d


## After the woods: orchards and gardens planted by the settlement (inside
## enclosed fields, along a plain's approach road), and no trees on the sea
## or in the ditch.
static func _city_post(lay: Dictionary, veg: PackedByteArray, vw: int, vh: int) -> void:
	if not lay.has("post_veg"):
		return
	for r in lay["post_veg"]:
		var a: Array = r
		_veg_rect(veg, vw, vh, int(a[0]), int(a[1]), int(a[2]), int(a[3]), int(a[4]))
	lay.erase("post_veg")
	for k in veg.size():
		if (veg[k] & (V_WATER | V_DITCH)) != 0:
			veg[k] &= ~V_DENS


# ------------------------------------------------------------- woods ------

## Woods: smooth integer blobs (big ones for the woods, small ones to break
## up their edges), a height term so the edges follow the contours, then
## thresholds that give `dens`% x 0.55 of the map as trees (a quarter of
## that dense, half medium or denser). Blob positions are drawn in the box
## (ox, oy, bw, bh) metres.
static func _forest(veg: PackedByteArray, vw: int, vh: int, dens: int, seed_v: int, hgt: Dictionary,
		ox: int, oy: int, bw: int, bh: int, excl: Array, sym: int, land: bool = false,
		lcells: PackedByteArray = PackedByteArray(), ow: int = 0, oh: int = 0, rg: Dictionary = {},
		organic: bool = false) -> void:
	var rng := _rng(seed_v)
	var f := PackedInt32Array()
	f.resize(vw * vh)
	f.fill(0)
	var nb := 4 + dens / 10 + _r(rng, 3)
	for b in nb:
		var bx := ox + _r(rng, bw)
		var by := oy + _r(rng, bh)
		var rad := (28 + _r(rng, 50)) * (70 + dens) / 100
		if land:
			# Long woods lying along the contour where they grow (landforms):
			# 1.7 x as long, 0.6 x as wide.
			var cd := Land.contour_at(hgt, bx, by)
			if cd >= 0:
				_blob_long(f, vw, vh, bx, by, rad * 17 / 10, rad * 6 / 10, cd, 800)
				continue
		_blob(f, vw, vh, bx, by, rad, 1000 if not land else 800)
	var ns := 14 + dens / 3
	for b in ns:
		var bx := ox + _r(rng, bw)
		var by := oy + _r(rng, bh)
		var amp := 420 if _r(rng, 2) == 0 else -420
		_blob(f, vw, vh, bx, by, 8 + _r(rng, 14), amp)
	if land:
		# The land's own terms: valley floors, lower slopes, river banks, the
		# lee of the ridges; no woods on crests, steep faces or rock.
		Land.forest_terms(f, vw, vh, hgt, rg, lcells, ow, oh, seed_v)
	elif int(hgt.get("on", 0)) != 0:
		var h: PackedInt32Array = hgt["h"]
		var nx := int(hgt["nx"])
		var mean := 0
		for v in h:
			mean += v
		mean /= maxi(h.size(), 1)
		for j in vh:
			for i in vw:
				var hv := h[mini(j, int(hgt["ny"]) - 1) * nx + mini(i, nx - 1)]
				f[j * vw + i] += clampi((hv - mean) * 40 / M, -500, 500)
	# Irregular outlines: two octaves of lattice noise (plus or minus about 12 % of a blob's height) on the density, so the
	# threshold's contour wanders a few metres instead of tracing a smooth circle.
	var nsv := (seed_v + 91) & 0xFFFF
	for j in (vh if organic else 0):
		for i in vw:
			var nn := (_vnoise(nsv, i * 4, j * 4, 36) * 2 + _vnoise(nsv + 3, i * 4, j * 4, 14)) / 3
			f[j * vw + i] += (nn - 512) * 240 / 1024
	# Thresholds from the histogram: coverage cov% of the cells.
	var cov := dens * 55 / 100
	var hist := PackedInt32Array()
	hist.resize(2048)
	hist.fill(0)
	for v in f:
		hist[clampi(v + 1024, 0, 2047)] += 1
	var t1 := _quantile(hist, f.size() * cov / 100)
	var t2 := _quantile(hist, f.size() * cov * 55 / 10000)
	var t3 := _quantile(hist, f.size() * cov * 25 / 10000)
	for k in f.size():
		var b := clampi(f[k] + 1024, 0, 2047)
		var d := 0
		if b >= t3:
			d = 3
		elif b >= t2:
			d = 2
		elif b >= t1:
			d = 1
		if d > 0:
			veg[k] = (veg[k] & ~V_DENS) | d
	for e in excl:
		var a: Array = e
		if a.size() > 4:
			_clear_organic(veg, vw, vh, int(a[0]), int(a[1]), int(a[2]), int(a[3]), seed_v)
		else:
			_veg_rect(veg, vw, vh, int(a[0]), int(a[1]), int(a[2]), int(a[3]), 0)
	if sym != 0:
		var last := veg.size() - 1
		for k in (veg.size() + 1) / 2:
			var d0 := mini(veg[k] & V_DENS, veg[last - k] & V_DENS)
			veg[k] = (veg[k] & ~V_DENS) | d0
			veg[last - k] = (veg[last - k] & ~V_DENS) | d0


## Integer lattice noise 0..1023 at (x, y) m: hashed lattice points `l` m apart, smoothly blended (no floats).
static func _vnoise(seed_v: int, x: int, y: int, l: int) -> int:
	var ix := x / l
	var iy := y / l
	var fx := (x - ix * l) * 1024 / l
	var fy := (y - iy * l) * 1024 / l
	fx = fx * fx * (3072 - 2 * fx) >> 20
	fy = fy * fy * (3072 - 2 * fy) >> 20
	var a := _lat(seed_v, ix, iy)
	var b := _lat(seed_v, ix + 1, iy)
	var c := _lat(seed_v, ix, iy + 1)
	var d := _lat(seed_v, ix + 1, iy + 1)
	var top := a + ((b - a) * fx >> 10)
	var bot := c + ((d - c) * fx >> 10)
	return top + ((bot - top) * fy >> 10)


static func _lat(seed_v: int, ix: int, iy: int) -> int:
	var h := (ix * 374761393 + iy * 668265263 + seed_v * 1274126177 + 12345) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return (h ^ (h >> 16)) & 1023


## A field battle's clearing in the woods (the centre of both deployment zones) with an organic edge: a rounded
## rectangle (corner radius 36 m) whose outline is moved by two octaves of lattice noise, from 6 m in to 20 m out of
## the old rectangle, and a 10 m fringe of thin trees (density 1) outside it. Integers, deterministic from the map seed.
static func _clear_organic(veg: PackedByteArray, vw: int, vh: int, x0: int, y0: int, x1: int, y1: int,
		seed_v: int) -> void:
	var rad := 36
	var pad := 30
	var sv := seed_v & 0xFFFF
	var cxm := (x0 + x1) / 2
	var cym := (y0 + y1) / 2
	for j in range(maxi((y0 - pad) / 4, 0), mini((y1 + pad) / 4 + 1, vh)):
		var y := j * 4 + 2
		for i in range(maxi((x0 - pad) / 4, 0), mini((x1 + pad) / 4 + 1, vw)):
			var x := i * 4 + 2
			var k := j * vw + i
			if (veg[k] & V_DENS) == 0:
				continue
			# Distance (m) outside the rounded rectangle (negative inside).
			var qx := absi(x - cxm) - ((x1 - x0) / 2 - rad)
			var qy := absi(y - cym) - ((y1 - y0) / 2 - rad)
			var d: int
			if qx > 0 and qy > 0:
				d = FM.isqrt(qx * qx + qy * qy) - rad
			else:
				d = maxi(qx, qy) - rad
			var n := (_vnoise(sv, x, y, 30) * 3 + _vnoise(sv + 7, x, y, 11) * 2) / 5   # 0..1023
			var e := d - (n * 26 / 1024 - 6)
			if e < 0:
				veg[k] &= ~V_DENS
			elif e < 10 and (veg[k] & V_DENS) > 1:
				veg[k] = (veg[k] & ~V_DENS) | 1


## Lowest histogram bin b such that at most `want` cells lie at or above b
## (2048 = none).
static func _quantile(hist: PackedInt32Array, want: int) -> int:
	if want <= 0:
		return 2048
	var acc := 0
	var b := 2047
	while b >= 0:
		if acc + hist[b] > want:
			return b + 1
		acc += hist[b]
		b -= 1
	return 0


## Add amp x (1 - t^2)^2 to the 4 m cells within an ellipse round (x, y):
## half length ra along angle dir, half width rc across (metres); t^2 =
## (along / ra)^2 + (across / rc)^2.
static func _blob_long(f: PackedInt32Array, vw: int, vh: int, x: int, y: int, ra: int, rc: int, dir: int,
		amp: int) -> void:
	ra = maxi(ra, 2)
	rc = maxi(rc, 2)
	var c := FM.cos_a(dir)
	var s := FM.sin_a(dir)
	for j in range(maxi((y - ra) / 4, 0), mini((y + ra) / 4 + 1, vh)):
		var dy := (j * 4 + 2 - y) * 4
		for i in range(maxi((x - ra) / 4, 0), mini((x + ra) / 4 + 1, vw)):
			var dx := (i * 4 + 2 - x) * 4
			var al := (dx * c + dy * s) / FM.TRIG_ONE   # quarter metres
			var ac := (dy * c - dx * s) / FM.TRIG_ONE
			var t2 := al * al * 1024 / (ra * ra * 16) + ac * ac * 1024 / (rc * rc * 16)
			if t2 >= 1024:
				continue
			var u := 1024 - t2
			f[j * vw + i] += amp * (u * u >> 10) / 1024


## Add amp x (1 - d^2/r^2)^2 to the 4 m cells within r metres of (x, y).
static func _blob(f: PackedInt32Array, vw: int, vh: int, x: int, y: int, r: int, amp: int) -> void:
	var r2 := r * r * 16  # quarter-metre units: cell centres are at 4i + 2
	for j in range(maxi((y - r) / 4, 0), mini((y + r) / 4 + 1, vh)):
		var dy := (j * 4 + 2 - y) * 4
		if dy * dy >= r2:
			continue
		for i in range(maxi((x - r) / 4, 0), mini((x + r) / 4 + 1, vw)):
			var dx := (i * 4 + 2 - x) * 4
			var d2 := dx * dx + dy * dy
			if d2 >= r2:
				continue
			var u := 1024 - d2 * 1024 / r2
			f[j * vw + i] += amp * (u * u >> 10) / 1024


# -------------------------------------------------------------- city ------

static func _city(p: Dictionary, kind: int, w_m: int, h_m: int, out: Dictionary, excl: Array,
		hgt: Dictionary = {}, pal: int = PAL_PLAIN) -> Dictionary:
	if int(p["plan"]) == PLAN_RING:
		return _city_ring(p, w_m, h_m, out, excl)
	return _city_plan(p, kind, w_m, h_m, out, excl, hgt, pal)


## The original ring (PLAN_RING): generate the city (canonical frame) into
## `out` and append the areas kept free of woods to `excl`. Returns the
## layout (metres). Random numbers are drawn as they always were, so these
## maps are the same as before (plus stairs at the towers).
static func _city_ring(p: Dictionary, w_m: int, h_m: int, out: Dictionary, excl: Array) -> Dictionary:
	var level: int = p["level"]
	var walls: int = p["walls"]
	var rng := _rng(int(p["seed"]))
	var fr := city_frame(p, w_m, h_m)
	var cx := fr.x
	var cy := fr.y
	var r0 := fr.z
	var ow := w_m / 2
	var oh := h_m / 2
	var obs := PackedByteArray()
	obs.resize(ow * oh)
	obs.fill(C_OPEN)
	# Masks over the obstacle grid: inside the footprint, kept open (streets,
	# plaza, ring road, gate squares), occupied by a landmark.
	var inside := PackedByteArray()
	inside.resize(ow * oh)
	inside.fill(0)
	var keep := PackedByteArray()
	keep.resize(ow * oh)
	keep.fill(0)
	# Footprint polygon: the same angles and radius factors for every level
	# (from the seed), scaled by the level's radius.
	var nv := 7 + _r(rng, 4)
	var vx := PackedInt32Array()
	var vy := PackedInt32Array()
	for k in nv:
		var ang := (k * 1024 / nv + _rr(rng, -22, 22)) & 1023
		var rad := r0 * _rr(rng, 90, 112) / 100
		vx.append(cx + FM.cos_a(ang) * rad / FM.TRIG_ONE)
		vy.append(cy + FM.sin_a(ang) * rad / FM.TRIG_ONE)
	# Random numbers drawn in a fixed order whatever the level and walls.
	var plaza_jx := _rr(rng, -8, 8)
	var plaza_jy := _rr(rng, -6, 6)
	var gate_jit: Array = []
	for k in 4:
		gate_jit.append(_rr(rng, -100, 100))
	_fill_poly(inside, ow, oh, vx, vy)
	var t: int = WALL_T[walls]
	var pp: int = WALL_P[walls]
	var inner := t - pp - WALK_W
	var wall_h: int = WALL_H[walls]
	var tow_r := t / 2 + 2              # vertex tower radius
	var trg := t / 2 + 1             # gate tower radius
	var px := cx + plaza_jx
	var py := cy + plaza_jy
	var hs: int = PLAZA_HS[level]
	var ed := _edges(vx, vy, cx, cy, true)
	var en_x: PackedInt32Array = ed["nx"]
	var en_y: PackedInt32Array = ed["ny"]
	var ee_x: PackedInt32Array = ed["ex"]
	var ee_y: PackedInt32Array = ed["ey"]
	var elen: PackedInt32Array = ed["len"]
	# Gates: the edge facing the attackers (down) first, then left, right, up.
	var gates: Array = []
	if walls > 0:
		var ngates := clampi(5 - walls, 2, 2 + level)
		var prefs: Array = [256, 768] if ngates == 2 else ([256, 512, 0] if ngates == 3 else [256, 512, 0, 768])
		var used := {}
		for gi in prefs.size():
			var want: int = prefs[gi]
			var best := -1
			var best_d := 0
			for k in nv:
				if used.has(k) or elen[k] < 2 * (GATE_HW + 2 * trg) + 6:
					continue
				var na := FM.atan2_a(en_y[k], en_x[k])
				var d := absi(FM.angle_diff(na, want))
				# Spread the gates: not next to one already chosen if possible.
				if used.has((k + 1) % nv) or used.has((k + nv - 1) % nv):
					d += 200
				if best < 0 or d < best_d:
					best = k
					best_d = d
			if best < 0:
				continue
			used[best] = true
			var l := elen[best]
			var room := l / 2 - GATE_HW - 2 * trg - 3
			var along := l / 2 + clampi(int(gate_jit[gi]) * l / 1600, -maxi(room, 0), maxi(room, 0))
			gates.append(_mk_gate(vx, vy, ed, best, along, GATE_HW, trg, t, 1 if gates.is_empty() else 0, 0, 0))
	# Wall band, ring road (distance from the wall line, inside / outside).
	var towers: Array = []
	if walls > 0:
		_wall_band(obs, keep, inside, ow, oh, vx, vy, t, pp, inner)
		for k in nv:
			_disc(obs, ow, oh, vx[k], vy[k], tow_r, C_TOWER)
			towers.append([vx[k], vy[k], tow_r, 0, 0])
		for g in gates.size():
			_gate_raster(obs, keep, ow, oh, gates[g], g, ed, t, 0, towers)
	# Plaza and main streets.
	var streets: Array = []
	var wr := int(p.get("wring", 0)) != 0   # (the West's buildings in the ring: _wr_fill)
	var msw: int = [3, 4, 4][level] if not wr else WR_STREET
	if walls > 0:
		for gd in gates:
			streets.append([int(gd["ix"]), int(gd["iy"]), px, py, msw])
	else:
		var dirs: Array = [256, 512, 0, 768]
		for k in (3 if level == 0 else 4):
			var a: int = dirs[k]
			var l := r0 * 135 / 100
			streets.append([px, py, cx + FM.cos_a(a) * l / FM.TRIG_ONE, cy + FM.sin_a(a) * l / FM.TRIG_ONE, msw])
	for s in streets:
		_keep_seg(keep, ow, oh, s[0], s[1], s[2], s[3], s[4])
	_keep_rect(keep, ow, oh, px - hs, py - hs, px + hs, py + hs)
	# Landmarks (bigger buildings) by the plaza and the main gate.
	var occ := PackedByteArray()
	occ.resize(ow * oh)
	occ.fill(0)
	var buildings: Array = []
	var lm := _landmarks(p, px, py, hs, msw, gates, cx, cy, r0, false) if not wr else []
	for b in lm:
		var a: Array = b
		if _rect_free(inside, keep, occ, ow, oh, a[1], a[2], a[3], a[4]):
			_mark_rect(occ, ow, oh, a[1], a[2], a[3], a[4])
			buildings.append([a[1], a[2], a[3], a[4], a[0], a[5], SH_RECT])
	# Houses on a jittered block grid (fixed by the seed over the largest
	# footprint, so a town grows into the same city).
	var cols := PackedInt32Array()  # block x0, x1 pairs
	var x := cx - EXT
	var street_xs := PackedInt32Array()
	while x < cx + EXT:
		var bwid := 2 * _rr(rng, 8, 14)
		cols.append(x)
		cols.append(x + bwid)
		var sw := 4 if _r(rng, 3) > 0 else 6
		street_xs.append(x + bwid + sw / 2)
		x += bwid + sw
	var rows := PackedInt32Array()
	var y := cy - EXT
	var street_ys := PackedInt32Array()
	while y < cy + EXT:
		var bh2 := 2 * _rr(rng, 8, 13)
		rows.append(y)
		rows.append(y + bh2)
		var sw2 := 4 if _r(rng, 3) > 0 else 6
		street_ys.append(y + bh2 + sw2 / 2)
		y += bh2 + sw2
	var inset := 1
	for rj in rows.size() / 2:
		for ci in cols.size() / 2:
			var bx0 := cols[ci * 2]
			var bx1 := cols[ci * 2 + 1]
			var by0 := rows[rj * 2]
			var by1 := rows[rj * 2 + 1]
			# Lots of about 10 m; a house fills its lot less a metre all
			# round (2 m alleys), villages smaller houses with yards.
			var nxl := maxi((bx1 - bx0 + 3) / 10, 1)
			var nyl := maxi((by1 - by0 + 3) / 10, 1)
			for ly in nyl:
				for lx in nxl:
					var roll := _r(rng, 100)
					var jx := _r(rng, 3)
					var jy := _r(rng, 3)
					var lx0 := bx0 + (bx1 - bx0) * lx / nxl
					var lx1 := bx0 + (bx1 - bx0) * (lx + 1) / nxl
					var ly0 := by0 + (by1 - by0) * ly / nyl
					var ly1 := by0 + (by1 - by0) * (ly + 1) / nyl
					if roll >= int(BUILT_PCT[level]):
						continue
					var hx0 := lx0 + inset + (jx if level == 0 else jx / 2)
					var hy0 := ly0 + inset + (0 if level > 0 else jy / 2)
					var hx1 := lx1 - inset
					var hy1 := ly1 - inset - (jy if level == 0 else jy / 2)
					if hx1 - hx0 < 4 or hy1 - hy0 < 4:
						continue
					if not wr and _rect_free(inside, keep, occ, ow, oh, hx0, hy0, hx1, hy1):
						_mark_rect(occ, ow, oh, hx0, hy0, hx1, hy1)
						var hst := _house_style(p, inside, ow, oh, cx, cy, (hx0 + hx1) / 2, (hy0 + hy1) / 2)
						buildings.append([hx0, hy0, hx1, hy1, B_HOUSE, hst, SH_RECT])
	# (The ring's draws above are made either way, so the fields below are the same.)
	var wc: Dictionary = {}
	var wextra := PackedInt32Array()
	if wr:
		var own := PackedInt32Array()
		own.resize(ow * oh)
		own.fill(0)
		var blk := PackedByteArray()
		blk.resize(ow * oh)
		blk.fill(0)
		wc = {"ow": ow, "oh": oh, "inside": inside, "keep": keep, "blk": blk, "own": own, "obs": obs, "hgt": {},
			"buildings": buildings, "props": [], "lowwalls": [], "rng": _rng(int(p["seed"]) * 29 + 7),
			"founder": int(p["founder"])}
		wextra = _wr_fill(wc, px, py, hs, streets, cx, cy, r0)
	for b in buildings:
		var a: Array = b
		if not wr:
			_set_rect(obs, ow, oh, a[0], a[1], a[2], a[3], C_BUILDING)  # (_w_put marks its own cells)
	# Vegetation bits: urban, roads, plaza (4 m cells sample their centre).
	var veg: PackedByteArray = out["veg"]
	var vw: int = out["vw"]
	var vh: int = out["vh"]
	for j in vh:
		for i in vw:
			var oc := mini(j * 2 + 1, oh - 1) * ow + mini(i * 2 + 1, ow - 1)
			if inside[oc] != 0:
				veg[j * vw + i] |= V_URBAN
	for s in streets:
		_veg_seg(veg, vw, vh, s[0], s[1], s[2], s[3], s[4], V_ROAD)
	for j in range(maxi((py - hs) / 4, 0), mini((py + hs) / 4 + 1, vh)):
		for i in range(maxi((px - hs) / 4, 0), mini((px + hs) / 4 + 1, vw)):
			veg[j * vw + i] |= V_PLAZA
	# Wall walkway segments between towers and gates, stairs at their ends.
	var segs: Array = []
	if walls > 0:
		var cut := PackedInt32Array()
		cut.resize(nv)
		cut.fill(tow_r + 1)
		var nosea := PackedInt32Array()
		nosea.resize(nv)
		nosea.fill(0)
		segs = _segments(vx, vy, ed, gates, cut, t, pp, inner, nosea, 0, 0)
		_stairs(obs, inside, ow, oh, segs, t, inner)
	# Outside: orchards and fields at low levels, cleared ground near high
	# walls, the approach and the attackers' deployment free of trees.
	var mg: Dictionary = gates[0] if not gates.is_empty() else {"ix": cx, "iy": cy + r0 * 3 / 4}
	var rmax := r0 * 112 / 100
	var gate_y := (int(mg["y"]) + t / 2) if walls > 0 else cy + rmax
	var att_y := gate_y + APPROACH
	var att_x: int = int(mg["x"]) if walls > 0 else cx
	var fields: Array = []
	var nf := 4 + _r(rng, 4)
	for k in 8:
		var a := _r(rng, 1024)
		var dist := rmax + 35 + _r(rng, 90)
		var fw := 2 * _rr(rng, 10, 20)
		var fh := 2 * _rr(rng, 8, 16)
		var kind := 1 + _r(rng, 2)
		if wr:
			kind = 2  # (the lesson's village: garden plots, no Mediterranean orchards)
		if k >= nf or level == 2 or walls >= 2:
			continue
		var fx := cx + FM.cos_a(a) * dist / FM.TRIG_ONE
		var fy := cy + FM.sin_a(a) * dist / FM.TRIG_ONE
		if (absi(fx - att_x) < 50 + fw / 2 and fy > cy) or fy + fh / 2 > att_y - 30:
			continue
		if fx - fw / 2 < 4 or fy - fh / 2 < 4 or fx + fw / 2 > w_m - 4:
			continue
		fields.append([fx - fw / 2, fy - fh / 2, fx + fw / 2, fy + fh / 2, kind])
	excl.append([cx - rmax - 25, cy - rmax - 25, cx + rmax + 25, cy + rmax + 25])
	if walls >= 2:
		excl.append([cx - rmax - 60, cy - rmax - 60, cx + rmax + 60, cy + rmax + 60])
	excl.append([att_x - 40, cy, att_x + 40, att_y + 120])
	excl.append([w_m * 10 / 100, att_y - 20, w_m * 90 / 100, h_m])
	var nav_nodes := _nav_graph(obs, ow, oh, w_m, h_m, vx, vy, en_x, en_y, ee_x, ee_y, elen, gates,
		cx, cy, r0, t, tow_r, px, py, hs, streets, street_xs, street_ys, inside, walls, wextra)
	out["obs"] = obs
	out["ow"] = ow
	out["oh"] = oh
	out["obs_on"] = 1
	out["city_on"] = 1
	var poly := PackedInt32Array()
	for k in nv:
		poly.append(vx[k])
		poly.append(vy[k])
	var mouths: Array = []
	if walls == 0:
		for s in streets:
			var a: Array = s
			mouths.append([int(a[2]), int(a[3]), FM.atan2_a(int(a[3]) - int(a[1]), int(a[2]) - int(a[0]))])
	var lay := {"cx": cx, "cy": cy, "r0": r0, "level": level, "walls": walls, "def": int(p["def"]),
		"seed": int(p["seed"]), "t": t, "pp": pp, "inner": inner, "wall_h_m": wall_h,
		"build_h_m": BUILD_H[level], "poly": poly, "gates": gates, "towers": towers,
		"plaza": [px, py, hs, hs + CAPTURE_EXTRA], "agora": [px, py, hs], "cit": {},
		"streets": streets, "mouths": mouths, "buildings": buildings,
		"fields": fields, "segs": segs, "att_x": att_x, "att_y": att_y, "nav": nav_nodes,
		"gate_hp": GATE_HP[walls], "plan": PLAN_RING, "site": SITE_PLAIN, "coast": 0, "ditch": 0,
		"sea": {}, "palisade": 1 if level == 0 and walls > 0 else 0, "enclosed": 0,
		"founder": int(p["founder"]), "owner": int(p["owner"]), "banner": int(p["banner"])}
	if wr:
		lay["wring"] = 1   # (the view draws the West's pieces: game/battlekit.gd _build_west)
		lay["props"] = wc["props"]
		lay["lowwalls"] = wc["lowwalls"]
	out["city"] = lay
	# Orchards are trees; fields are a view bit.
	for f in fields:
		var a: Array = f
		if int(a[4]) == 1:
			_veg_rect(veg, vw, vh, a[0], a[1], a[2], a[3], 1)
		else:
			for j in range(maxi(int(a[1]) / 4, 0), mini(int(a[3]) / 4 + 1, vh)):
				for i in range(maxi(int(a[0]) / 4, 0), mini(int(a[2]) / 4 + 1, vw)):
					veg[j * vw + i] |= V_FIELD
	return lay


# ------------------------------- the native lesson's village (2026-11-01) --
# docs/design/siege_and_towns.md "The native lesson's village (as built, 2026-11-01)". A ring village
# (PLAN_RING: its timber palisade, wooden gates, streets and plaza as the ring lays them) whose lots hold
# the West's building records (sim/mapgen.gd _w_put: quads with height and material) instead of the
# antiquity block grid: city key "wring": 1, Scenarios.native_lesson only. A chapel, the alcalde's house,
# a tavern and a store face the plaza; houses and a shop line the streets; houses, then shacks, face the
# plaza from the back lots, thinning toward the palisade; wings, lean-tos, yard walls and goods as in the
# West's towns. Its own RNG; the ring's draws are made as before, so the fields outside lie where they did.
const WR_STREET := 4        # a street's half width kept clear (gate to plaza; drawn 4 m wide)
const WR_GAP := 2           # a front this far off a street or the plaza
const WR_LATTICE := 8          # the back lots: a candidate every this many metres
const WR_NODE := 10         # street graph nodes over the open ground inside, this far apart


## Puts a building whose front's middle is at (mx, my) m, its depth along the unit vector (nx, ny) (Q12)
## away from the street: front fw m, depth fd m (_w_put's rules). Returns [record, front-left x cm, y cm,
## ux, uy] or [].
static func _wr_put(wc: Dictionary, mx: int, my: int, nx: int, ny: int, fw: int, fd: int, kd: int, hd: int,
		mat: int) -> Array:
	var ux := ny
	var uy := -nx
	var fx := mx * 100 - ux * fw * 50 / FM.TRIG_ONE
	var fy := my * 100 - uy * fw * 50 / FM.TRIG_ONE
	var rec := _w_put(wc, fx, fy, ux, uy, nx, ny, fw, fd, kd, hd, mat, -1)
	if rec.is_empty():
		return []
	return [rec, fx, fy, ux, uy]


## A prop `back` m in front of a placed building's front (pl from _wr_put, front fw m), `along` m off its
## middle; turned along the front.
static func _wr_goods(wc: Dictionary, pl: Array, fw: int, kind: int, along: int, back: int) -> void:
	var fx: int = pl[1]
	var fy: int = pl[2]
	var ux: int = pl[3]
	var uy: int = pl[4]
	var mx := fx + ux * (fw * 50 + along * 100) / FM.TRIG_ONE
	var my := fy + uy * (fw * 50 + along * 100) / FM.TRIG_ONE
	# (In front: against n, which is (-uy, ux).)
	_w_prop(wc, kind, (mx - (-uy) * back * 100 / FM.TRIG_ONE) / 100, (my - ux * back * 100 / FM.TRIG_ONE) / 100,
		FM.atan2_a(uy, ux))


## Fills the ring village's lots with the West's buildings (wc: _w_put's grids over the ring's obs,
## inside and keep). Returns the extra street graph nodes (x, y pairs) over the open ground inside.
static func _wr_fill(wc: Dictionary, px: int, py: int, hs: int, streets: Array, cx: int, cy: int,
		r0: int) -> PackedInt32Array:
	var rng: PackedInt32Array = wc["rng"]
	var founder: int = wc["founder"]
	var one := FM.TRIG_ONE
	# The plaza's sides (west, east, north, south): front middle and the outward unit vector.
	var sides: Array = [[px - hs - WR_GAP, py, -one, 0], [px + hs + WR_GAP, py, one, 0],
		[px, py - hs - WR_GAP, 0, -one], [px, py + hs + WR_GAP, 0, one]]
	# Landmarks on the plaza: [kind, front, depth, height dm, sides in preference order]; each the first
	# side and place along it (the middle, then either corner) where it fits.
	var lms: Array = [[B_TEMPLE, 9, 15, 85, [2, 0, 1, 3]], [B_GOVERNOR, 13, 10, 68, [0, 1, 3, 2]],
		[B_TAVERN, 10, 8, 58, [1, 3, 0, 2]], [B_STORE, 8, 7, 46, [3, 1, 0, 2]]]
	for lm in lms:
		var a: Array = lm
		var kd: int = a[0]
		var fw: int = a[1]
		var fd: int = a[2]
		var pl: Array = []
		for si in a[4]:
			var sd: Array = sides[int(si)]
			var nx: int = sd[2]
			var ny: int = sd[3]
			var s := hs - fw / 2
			for off in [0, -s, s, -s - 3, s + 3]:
				if not pl.is_empty():
					break
				# (Along the side: u = (ny, -nx).)
				var mx: int = int(sd[0]) + ny * int(off) / one
				var my: int = int(sd[1]) - nx * int(off) / one
				pl = _wr_put(wc, mx, my, nx, ny, fw, fd, kd, int(a[3]), _w_mat(rng, kd, founder))
			if not pl.is_empty():
				break
		if pl.is_empty():
			continue
		if kd == B_TAVERN:
			_wr_goods(wc, pl, fw, P_BARRELS, -fw / 2 + 2, 2)
			_wr_goods(wc, pl, fw, P_BARRELS, fw / 2 - 1, 2)
		elif kd == B_STORE:
			_wr_goods(wc, pl, fw, P_CRATES, -fw / 2 + 1, 2)
			_wr_goods(wc, pl, fw, P_CART, fw / 2 + 2, 3)
		elif kd == B_GOVERNOR:
			var idx: int = (wc["buildings"] as Array).size() - 1
			_w_extras(wc, pl[0], idx, pl[1], pl[2], pl[3], pl[4], -int(pl[4]), int(pl[3]), fw, fd, kd, 10, 0, 0, 1,
				pl[3], pl[4])
	# The guardhouse (Barracks) inside the main gate, beside its street, facing it.
	if not streets.is_empty():
		var g0: Array = streets[0]
		var gdx := int(g0[2]) - int(g0[0])
		var gdy := int(g0[3]) - int(g0[1])
		var ga := FM.atan2_a(gdy, gdx)
		for sg in [1, -1]:
			var gside: int = sg
			var na := (ga + 256 * gside) & 1023
			var off := WR_STREET + WR_GAP
			var mx := int(g0[0]) + FM.cos_a(ga) * 14 / one + FM.cos_a(na) * off / one
			var my := int(g0[1]) + FM.sin_a(ga) * 14 / one + FM.sin_a(na) * off / one
			var pl := _wr_put(wc, mx, my, FM.cos_a(na), FM.sin_a(na), 11, 7, B_BARRACKS, 55, MAT_STONE)
			if not pl.is_empty():
				_wr_goods(wc, pl, 11, P_CRATES, -3, 2)
				break
	# The streets (gate to plaza): lots both sides, houses and a shop near the plaza, houses and shacks
	# toward the gate, a little turned, uneven gaps and setbacks.
	for st in streets:
		var sa: Array = st
		var ax := int(sa[2])
		var ay := int(sa[3])
		var ddx := int(sa[0]) - ax
		var ddy := int(sa[1]) - ay
		var l := maxi(FM.approx_len(ddx, ddy), 1)
		var da := FM.atan2_a(ddy, ddx)
		for sg in [1, -1]:
			var side: int = sg
			var s := hs + 3 + _r(rng, 3)
			while s < l - 10:
				var f := s * 100 / l
				var r := _r(rng, 100)
				var kd := B_HOUSE
				if f < 60:
					kd = B_SHOP if r < 22 else B_HOUSE
				elif r < 45:
					kd = B_SHACK
				var sz := _w_size(rng, kd)
				var mat := _w_mat(rng, kd, founder)
				var rot := _rr(rng, -10, 10)
				var sb := _r(rng, 2) + f / 50
				var gap := _rr(rng, 1, 3) + f / 30
				var roll := _r(rng, 100)
				var done := false
				for tries in 2:
					var fw := sz.x if tries == 0 else sz.x * 3 / 4
					var fd := sz.y if tries == 0 else sz.y * 3 / 4
					var c := s + fw / 2
					var qx := ax + FM.cos_a(da) * c / one
					var qy := ay + FM.sin_a(da) * c / one
					var na := (da + 256 * side + rot) & 1023
					var off := WR_STREET + WR_GAP + sb
					var mx := qx + FM.cos_a((da + 256 * side) & 1023) * off / one
					var my := qy + FM.sin_a((da + 256 * side) & 1023) * off / one
					var nx := FM.cos_a(na)
					var ny := FM.sin_a(na)
					var pl := _wr_put(wc, mx, my, nx, ny, fw, fd, kd, sz.z, mat)
					if not pl.is_empty():
						var idx: int = (wc["buildings"] as Array).size() - 1
						_w_extras(wc, pl[0], idx, pl[1], pl[2], pl[3], pl[4], nx, ny, fw, fd, kd, roll, 0, 0, 1, pl[3], pl[4])
						if kd == B_SHOP or roll >= 75:
							_wr_goods(wc, pl, fw, P_CRATES if roll % 3 == 0 else (P_BARRELS if roll % 3 == 1 else P_CART),
								fw / 2 - 1, 2)
						s += fw + gap
						done = true
						break
				if not done:
					s += 3
	# The back lots: a lattice over the village, each a house or a shack facing the plaza, built less
	# often and poorer toward the palisade.
	var ext := r0 * 112 / 100
	var gy := cy - ext
	while gy <= cy + ext:
		var gx := cx - ext
		while gx <= cx + ext:
			var jx := gx + _rr(rng, -3, 3)
			var jy := gy + _rr(rng, -3, 3)
			var r := _r(rng, 100)
			var r2 := _r(rng, 100)
			var turn := _rr(rng, -14, 14)
			var roll := _r(rng, 100)
			gx += WR_LATTICE
			var dx := jx - px
			var dy := jy - py
			var f := FM.approx_len(dx, dy) * 100 / maxi(r0, 1)
			if f > 110 or r >= 100 - f / 2:
				continue
			var kd := B_HOUSE
			if f >= 72:
				kd = B_SHACK if r2 < 75 else B_HOUSE
			elif f >= 45:
				kd = B_SHACK if r2 < 45 else B_HOUSE
			var sz := _w_size(rng, kd)
			var mat := _w_mat(rng, kd, founder)
			var na := (FM.atan2_a(dy, dx) + turn + (_rr(rng, -14, 14) if f >= 60 else 0)) & 1023
			var nx := FM.cos_a(na)
			var ny := FM.sin_a(na)
			for tries in 3:
				var fw := sz.x if tries == 0 else sz.x * (4 - tries) / 4
				var fd := sz.y if tries == 0 else sz.y * (4 - tries) / 4
				if fw < 4 or fd < 4:
					break
				# (The lot's middle on the lattice point: the front half its depth toward the plaza.)
				var pl := _wr_put(wc, jx - nx * fd / 2 / one, jy - ny * fd / 2 / one, nx, ny, fw, fd, kd, sz.z, mat)
				if not pl.is_empty():
					var idx: int = (wc["buildings"] as Array).size() - 1
					_w_extras(wc, pl[0], idx, pl[1], pl[2], pl[3], pl[4], nx, ny, fw, fd, kd, roll, 0, 0, 1, pl[3], pl[4])
					if roll >= 70:
						_wr_goods(wc, pl, fw, P_BARRELS if roll % 2 == 0 else P_CRATES, fw / 2 - 1, 2)
					break
		gy += WR_LATTICE
	# A cart inside the main gate, beside the street.
	if not streets.is_empty():
		var s0: Array = streets[0]
		var gdx := int(s0[2]) - int(s0[0])
		var gdy := int(s0[3]) - int(s0[1])
		var gl := maxi(FM.approx_len(gdx, gdy), 1)
		var qx := int(s0[0]) + gdx * 10 / gl - gdy * (WR_STREET + 2) / gl
		var qy := int(s0[1]) + gdy * 10 / gl + gdx * (WR_STREET + 2) / gl
		_w_prop(wc, P_CART, qx, qy, FM.atan2_a(gdy, gdx))
	# Street graph nodes over the open ground inside (the back lots are no grid: a man in a yard sees one).
	var out := PackedInt32Array()
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var inside: PackedByteArray = wc["inside"]
	var obs: PackedByteArray = wc["obs"]
	var ny2 := cy - ext
	while ny2 <= cy + ext:
		var nx2 := cx - ext
		while nx2 <= cx + ext:
			if nx2 >= 0 and ny2 >= 0 and nx2 / 2 < ow and ny2 / 2 < oh:
				var c := (ny2 / 2) * ow + nx2 / 2
				if inside[c] != 0 and obs[c] == C_OPEN:
					out.append(nx2)
					out.append(ny2)
			nx2 += WR_NODE
		ny2 += WR_NODE
	return out


## Landmarks by the plaza and the main gate from the buildings present:
## [kind, x0, y0, x1, y1, style]. The temple (the owner's shrine) is in the
## owner's style, the others in the style of whoever built them.
static func _landmarks(p: Dictionary, px: int, py: int, hs: int, msw: int, gates: Array, cx: int,
		cy: int, r0: int, shrine_village: bool) -> Array:
	var level: int = p["level"]
	var bld: Array = p["bld"]
	var bstyle: Array = p["bstyle"]
	var st_of := func(chain: int) -> int:
		var k := bld.find(chain)
		return int(bstyle[k]) if k >= 0 else int(p["founder"])
	var lm: Array = []
	if level >= 1:
		var tw := 16 if level == 1 else 20
		lm.append([B_TEMPLE, px - tw / 2, py - hs - 4 - tw * 13 / 10, px + tw / 2, py - hs - 4, int(p["owner"])])
	elif shrine_village:
		lm.append([B_TEMPLE, px - 5, py - hs - 14, px + 5, py - hs - 4, int(p["owner"])])
	if bld.has(1) and level >= 1:  # market: a long stoa on the plaza's left side
		lm.append([B_MARKET, px - hs - 12, py - hs, px - hs - 4, py + hs, st_of.call(1)])
	if bld.has(3) and level >= 1:
		lm.append([B_RANGE, px + hs + 4, py - hs, px + hs + 14, py, st_of.call(3)])
	if bld.has(5) and level >= 1:
		lm.append([B_WORKSHOP, px + hs + 4, py + 4, px + hs + 16, py + hs, st_of.call(5)])
	var mg: Dictionary = gates[0] if not gates.is_empty() else {"ix": cx, "iy": cy + r0 * 3 / 4}
	if bld.has(2):
		lm.append([B_BARRACKS, int(mg["ix"]) + msw + 4, int(mg["iy"]) - 34, int(mg["ix"]) + msw + 16, int(mg["iy"]) - 10, st_of.call(2)])
	if bld.has(4):
		lm.append([B_STABLES, int(mg["ix"]) - msw - 18, int(mg["iy"]) - 32, int(mg["ix"]) - msw - 4, int(mg["iy"]) - 12, st_of.call(4)])
	return lm


## Style (culture) of a house at (x, y): that of the settlement level at
## which its spot first lay inside the footprint (the footprint of a
## smaller level is this one shrunk about the centre).
static func _house_style(p: Dictionary, inside: PackedByteArray, ow: int, oh: int, cx: int, cy: int,
		x: int, y: int) -> int:
	var level: int = p["level"]
	var hst: Array = p["hstyle"]
	var r_now: int = R_LEVEL[level]
	for lv in level:
		var r_l: int = R_LEVEL[lv]
		var qx := cx + (x - cx) * r_now / r_l
		var qy := cy + (y - cy) * r_now / r_l
		if qx >= 0 and qy >= 0 and qx / 2 < ow and qy / 2 < oh and inside[(qy / 2) * ow + qx / 2] != 0:
			return int(hst[lv])
	return int(hst[level])


# --------------------------------------------------------- city plans ----

## Plan outline and parameters (canonical frame), drawn from the seed in a
## fixed order whatever the level and walls (so a town grows into the same
## city): the wall polygon (after the coast is cut off), towers per vertex,
## the agora, the citadel (fitted inside), lattice and block parameters.
## Shared with sim/terrain.gd (the citadel's knoll). Returns a Dictionary;
## its "rng" continues the draws for the houses.
static func plan_outline(p: Dictionary, kind: int, w_m: int, land: int = 1) -> Dictionary:
	var level: int = p["level"]
	var walls: int = p["walls"]
	var plan: int = p["plan"]
	var seed_v: int = p["seed"]
	var coast: int = p["coast"]
	var rng := _rng(seed_v * 7 + 3 + plan)
	var fr := city_frame(p, w_m, 0)
	var cx := fr.x
	var cy := fr.y
	var r0 := fr.z
	var rmax := r0 * 112 / 100
	var site := site_of(kind, seed_v)
	# The town's shape on its ground (landforms, slice 2d): long down a spur,
	# along a hill's contours or the shore, lobed by a few harmonics; the
	# castrum keeps its rectangle and the ring its circle.
	var sh := shape_of(p, kind) if land != 0 and plan != PLAN_CASTRUM and plan != PLAN_RING else PackedInt32Array()
	var high := not sh.is_empty() and (site == SITE_HILL or site == SITE_SPUR)
	var t := 0
	if walls > 0:
		t = WALL_T[walls] + (2 if plan == PLAN_PUNIC else 0)
	var tow_r := t / 2 + 2
	var trg := t / 2 + 1
	var hs: int = PLAZA_HS[level]
	var vx := PackedInt32Array()
	var vy := PackedInt32Array()
	var vt := PackedInt32Array()    # tower radius at each vertex (0 none, -1 default)
	var px := cx
	var py := cy
	var tsp := 0
	var g_want: Array = []
	var funnel := -1
	var cit_ang := 0
	var cit_dist := 0
	var cit_r := 0
	var lat_a := 0
	var lat_b := 0
	var seam := 0
	var blk_w := 20
	var blk_l := 20
	var blk_s := 4
	var built_extra := 0
	var n_gates := 2
	match plan:
		PLAN_CASTRUM:
			var hwf := _rr(rng, 76, 84)
			var hhf := _rr(rng, 70, 80)
			var rounded := _r(rng, 2)
			var chf := _rr(rng, 10, 16)
			var hw := r0 * hwf / 100
			var hh := r0 * hhf / 100
			var ch := r0 * chf / 100 if rounded != 0 else 0
			if ch > 0:
				vx = PackedInt32Array([cx + hw, cx + hw, cx + hw - ch, cx - hw + ch, cx - hw, cx - hw, cx - hw + ch, cx + hw - ch])
				vy = PackedInt32Array([cy - hh + ch, cy + hh - ch, cy + hh, cy + hh, cy + hh - ch, cy - hh + ch, cy - hh, cy - hh])
			else:
				vx = PackedInt32Array([cx + hw, cx + hw, cx - hw, cx - hw])
				vy = PackedInt32Array([cy - hh, cy + hh, cy + hh, cy - hh])
			px = cx + _rr(rng, -6, 6)
			py = cy + _rr(rng, -6, 6)
			tsp = _rr(rng, 28, 40)
			n_gates = _rr(rng, 3, 4)
			blk_w = 2 * _rr(rng, 10, 13)
			blk_l = blk_w
			blk_s = 4 + _r(rng, 2)
			built_extra = 6
			# (Street widths 2026-11-20: the streets between the insulae 2 m wider (6-7 m, 8-9 m clear of the houses);
			# the period is kept, so the insulae are 2 m smaller with the same lots, built closer (_houses_grid).)
			blk_w -= CASTRUM_WIDEN
			blk_l = blk_w
			blk_s += CASTRUM_WIDEN
		PLAN_POLIS:
			var nv := 8 + _r(rng, 4)
			for k in nv:
				var ang := (k * 1024 / nv + _rr(rng, -30, 30)) & 1023
				var rj := _rr(rng, 82, 114)
				var rad := mini(r0 * rj / 100, rmax)
				if not sh.is_empty():
					rad = mini(r0 * (98 + (rj - 98) / 2) / 100 * shape_pm(sh, ang) / 1000, rmax)
				vx.append(cx + FM.cos_a(ang) * rad / FM.TRIG_ONE)
				vy.append(cy + FM.sin_a(ang) * rad / FM.TRIG_ONE)
			var ag_a := (256 + _rr(rng, -200, 200)) & 1023
			var ag_d := r0 * _rr(rng, 15, 28) / 100
			px = cx + FM.cos_a(ag_a) * ag_d / FM.TRIG_ONE
			py = cy + FM.sin_a(ag_a) * ag_d / FM.TRIG_ONE
			cit_ang = (768 + _rr(rng, 90, 210) * (1 if _r(rng, 2) == 0 else -1)) & 1023
			if high:
				# The acropolis on the high point: the hill's top behind the
				# town, the far end of the spur.
				cit_ang = (768 + FM.angle_diff(cit_ang, 768) / 3) & 1023
			if coast != 0:
				cit_ang = (cit_ang + (256 if cit_ang > 768 else -256)) & 1023  # a front corner, off the sea
			cit_dist = r0 * 50 / 100
			if high and site == SITE_HILL:
				cit_dist = r0 * 40 / 100
			cit_r = _rr(rng, 20, 24)
			n_gates = _rr(rng, 2, 4)
			lat_a = _rr(rng, -70, 70)
			lat_b = lat_a + _rr(rng, 70, 130) * (1 if _r(rng, 2) == 0 else -1)
			if high:
				lat_a /= 3  # the main grid's streets along the contours
			seam = _r(rng, 1024)
			blk_w = 2 * _rr(rng, 8, 10)
			blk_l = 2 * _rr(rng, 15, 19)
			blk_s = 4 + _r(rng, 2)
		PLAN_PUNIC:
			var nv2 := 6 + _r(rng, 3)
			for k in nv2:
				var ang2 := (k * 1024 / nv2 + _rr(rng, -15, 15)) & 1023
				var rad2 := r0 * _rr(rng, 94, 106) / 100
				if not sh.is_empty():
					rad2 = mini(rad2 * shape_pm(sh, ang2) / 1000, rmax)
				vx.append(cx + FM.cos_a(ang2) * rad2 / FM.TRIG_ONE)
				vy.append(cy + FM.sin_a(ang2) * rad2 / FM.TRIG_ONE)
			var side_c := _r(rng, 2)
			var jc := _rr(rng, -60, 60)
			var jb := _rr(rng, -120, 120)
			cit_ang = ((512 * side_c + jc) if coast != 0 else (768 + (jb / 3 if high else jb))) & 1023
			cit_dist = r0 * 55 / 100
			cit_r = _rr(rng, 21, 25)
			var away := (cit_ang + 512) & 1023
			px = cx + FM.cos_a(away) * (r0 * 12 / 100) / FM.TRIG_ONE
			py = cy + FM.sin_a(away) * (r0 * 12 / 100) / FM.TRIG_ONE
			tsp = _rr(rng, 18, 24)
			n_gates = 2
			g_want = [256, 512 if _r(rng, 2) == 0 else 0]
			lat_a = _rr(rng, -24, 24)
			if high:
				lat_a /= 3
			lat_b = lat_a
			blk_w = 2 * _rr(rng, 7, 10)
			blk_l = 2 * _rr(rng, 10, 14)
			blk_s = 3 + _r(rng, 2)
			built_extra = 10
		_:  # PLAN_OPPIDUM
			var ea := r0 * _rr(rng, 98, 108) / 100
			var eb := r0 * _rr(rng, 78, 90) / 100
			var ki := (768 + _rr(rng, -150, 150)) & 1023
			var kd := _rr(rng, 12, 18)
			var phi := (256 + _rr(rng, -80, 80)) & 1023
			var depth := _rr(rng, 20, 26)
			var skew := _rr(rng, -8, 8)
			n_gates = 1 + _r(rng, 2)
			px = cx + _rr(rng, -8, 8)
			py = cy + _rr(rng, -8, 8)
			var mouth := 26
			var dlt := mouth * 163 / maxi(_opp_r(ea, eb, phi, ki, kd, sh, rmax), 1)
			var gw := 2 * (GATE_HW + 2 * trg) + 16
			var done := walls == 0
			for k in 16:
				var a := k * 64
				if walls > 0 and absi(FM.angle_diff(a, phi)) <= dlt + 20:
					continue
				if not done and a > phi:
					done = true
					funnel = _funnel(vx, vy, vt, cx, cy, ea, eb, ki, kd, phi, dlt, depth, skew, gw, tow_r + 2, sh, rmax)
				var r := _opp_r(ea, eb, a, ki, kd, sh, rmax)
				vx.append(cx + FM.cos_a(a) * r / FM.TRIG_ONE)
				vy.append(cy + FM.sin_a(a) * r / FM.TRIG_ONE)
				vt.append(0)
			if not done:
				funnel = _funnel(vx, vy, vt, cx, cy, ea, eb, ki, kd, phi, dlt, depth, skew, gw, tow_r + 2, sh, rmax)
	# Draws shared by every plan (fixed order).
	var gate_jit: Array = []
	for k in 4:
		gate_jit.append(_rr(rng, -100, 100))
	var field_depth := _rr(rng, 25, 35)
	var cit_jit: Array = []
	for k in CIT_N:
		cit_jit.append(_rr(rng, -2, 2))
	var sea_jit := _rr(rng, -100, 100)
	var mole_l := _rr(rng, 30, 45)
	var mole_e := _rr(rng, 15, 25) * (1 if _r(rng, 2) == 0 else -1)
	if vt.size() < vx.size():
		for k in range(vt.size(), vx.size()):
			vt.append(-1)
	# A town plan (tp_geom): its outline (every fourth point of the footprint), the plaza at the frame's
	# centre, the citadel at its landmark fort (else on its high ground), no funnel.
	var g := tp_geom(p) if land >= 0 else {}
	var tp_cit := ""
	if not g.is_empty():
		var foot: PackedInt32Array = g["foot"]
		vx = PackedInt32Array()
		vy = PackedInt32Array()
		vt = PackedInt32Array()
		for i in range(0, foot.size() - 1, 8):
			vx.append(cx + foot[i])
			vy.append(cy + foot[i + 1])
			vt.append(-1)
		px = cx
		py = cy
		funnel = -1
		sh = PackedInt32Array()
		var fi := tp_fort_pick(g["landmarks"])
		var tgt: Array = []
		if fi >= 0:
			var fl: Dictionary = (g["landmarks"] as Array)[fi]
			tgt = [int(fl["bx"]), int(fl["by"])]
			tp_cit = str(fl["p"])
			var ft := tp_foot(tp_cit)
			cit_r = clampi(maxi(int(ft[0]), int(ft[1])) * 6 / 10, 18, 25)
		elif (g["high"] as Array).size() == 2 and cit_r > 0:
			tgt = g["high"]
		if not tgt.is_empty():
			cit_ang = FM.atan2_a(int(tgt[1]), int(tgt[0]))
			cit_dist = clampi(FM.approx_len(int(tgt[0]), int(tgt[1])), hs + cit_r + 10, r0 * 70 / 100)
	# The sea cuts off the back of a coastal city along the shore.
	var onl := PackedInt32Array()
	onl.resize(vx.size())
	onl.fill(0)
	var cp := PackedInt32Array()
	if coast != 0 and not g.is_empty() and (g["shore"] as PackedInt32Array).size() >= 4:
		# (A plan's shore: the outline's points held on the land; those on it are the sea wall's.)
		cp = tp_coast(p, g, w_m, cx, cy)
		var yo := t / 2 if walls > 0 else 3
		for k in vx.size():
			var sy := shore_y(cp, vx[k]) + yo
			if vy[k] <= sy + 4:
				vy[k] = maxi(vy[k], sy)
				onl[k] = 1
				if walls > 0:
					vt[k] = tow_r
	elif coast != 0:
		cp = coast_params(p, w_m)
		var yoff := t / 2 if walls > 0 else 3
		var cl := _clip(vx, vy, vt, cp[2], cp[0] + yoff, cp[1], funnel)
		vx = cl[0]
		vy = cl[1]
		vt = cl[2]
		onl = cl[3]
		funnel = cl[4]
	var nv3 := vx.size()
	var esea := PackedInt32Array()
	esea.resize(nv3)
	for k in nv3:
		esea[k] = 1 if onl[k] != 0 and onl[(k + 1) % nv3] != 0 else 0
	for k in nv3:
		if vt[k] < 0:
			vt[k] = (tow_r if walls > 0 and plan != PLAN_OPPIDUM else 0)
			if onl[k] != 0 and walls > 0:
				vt[k] = tow_r
	# Citadel: walls and at least a town, fitted inside the outer wall and
	# clear of the agora (else none).
	var cit := Vector3i(0, 0, 0)
	if cit_r > 0 and walls > 0 and level >= 1:
		# Its spot, else the nearest that fits: turned up to 120 degrees
		# either way and pulled in toward the centre.
		if level == 1:
			cit_r -= 2
			cit_dist = cit_dist * 85 / 100
		var need := cit_r + t + RING_W + 4
		var sep := hs + cit_r + t / 2 + 10
		var found := false
		for pass_n in 2:
			# Second pass (small or coastal towns): the agora gives way.
			for da in [0, 50, -50, 100, -100, 150, -150]:
				var ca := (cit_ang + int(da)) & 1023
				var sx := cx + FM.cos_a(ca) * cit_dist / FM.TRIG_ONE
				var sy := cy + FM.sin_a(ca) * cit_dist / FM.TRIG_ONE
				for st in 7:
					var qx := sx + (cx - sx) * st / 8
					var qy := sy + (cy - sy) * st / 8
					if not _pt_in(vx, vy, qx, qy) or _poly_dist(vx, vy, qx, qy) < need:
						continue
					var dag := FM.approx_len(qx - px, qy - py)
					if dag < sep:
						if pass_n == 0:
							continue
						# Move the agora straight away from the citadel.
						var ux := (px - qx) * 1000 / maxi(dag, 1) if dag > 0 else 0
						var uy := (py - qy) * 1000 / maxi(dag, 1) if dag > 0 else 1000
						var ax := qx + ux * sep / 1000
						var ay := qy + uy * sep / 1000
						if not _pt_in(vx, vy, ax, ay) or _poly_dist(vx, vy, ax, ay) < hs + t / 2 + RING_W:
							continue
						px = ax
						py = ay
					cit = Vector3i(qx, qy, cit_r)
					found = true
					break
				if found:
					break
			if found:
				break
	if plan == PLAN_CASTRUM:
		n_gates = mini(n_gates, 2 + level)
		g_want = [256, 768] if n_gates == 2 else ([256, 512, 0] if n_gates == 3 else [256, 512, 0, 768])
	elif plan == PLAN_POLIS:
		n_gates = mini(n_gates, 2 + level)
		g_want = [256, 768] if n_gates == 2 else ([256, 512, 0] if n_gates == 3 else [256, 512, 0, 768])
	elif plan == PLAN_OPPIDUM:
		g_want = [768] if n_gates == 2 and level >= 1 else []
		if not g.is_empty():
			# (A town plan has no funnel: its main gate facing the attackers as the other plans', balance pass on
			# plan maps; it had none and the town could not be stormed.)
			g_want.push_front(256)
	return {"vx": vx, "vy": vy, "vt": vt, "esea": esea, "px": px, "py": py, "tsp": tsp, "g_want": g_want,
		"funnel": funnel, "cit": cit, "cit_jit": cit_jit, "lat_a": lat_a, "lat_b": lat_b, "seam": seam,
		"blk_w": blk_w, "blk_l": blk_l, "blk_s": blk_s, "built_extra": built_extra, "gate_jit": gate_jit,
		"field_depth": field_depth, "sea_jit": sea_jit, "mole_l": mole_l, "mole_e": mole_e, "cp": cp,
		"site": site, "t": t, "tow_r": tow_r, "trg": trg, "rng": rng, "cx": cx, "cy": cy, "r0": r0, "shape": sh,
		"tp_cit": tp_cit}


## Radius (m) of an oppidum's oval at angle a, with the kidney's dent.
static func _ell_r(ea: int, eb: int, a: int, ki: int, kd: int) -> int:
	var c := FM.cos_a(a)
	var s := FM.sin_a(a)
	var den := maxi(FM.isqrt(eb * c * eb * c + ea * s * ea * s), 1)
	var r := ea * eb * FM.TRIG_ONE / den
	var d := absi(FM.angle_diff(a, ki))
	if d < 200:
		var w := 200 - d
		r -= r * kd * (w * w / 200) / 20000
	return r


## An oppidum's radius at angle a on its shaped ground (the oval as it
## always was without a shape).
static func _opp_r(ea: int, eb: int, a: int, ki: int, kd: int, sh: PackedInt32Array, rmax: int) -> int:
	var r := _ell_r(ea, eb, a, ki, kd)
	if sh.is_empty():
		return r
	return mini(r * shape_pm(sh, a) / 1000, rmax)


## A settlement's shape on its ground (landforms, slice 2d; its own draws,
## so the plan's draws are as they were): [elongation, three harmonics
## (amplitude, phase), mean offset], all per mille of the radius. A spur
## town runs long down the spur (canonical y) and narrow across it; a hill
## town along the hill's contours (x), as does a town along the shore; the
## harmonics lobe the outline so no two towns are the same oval.
static func shape_of(p: Dictionary, kind: int) -> PackedInt32Array:
	var sd := int(p["seed"])
	var rng := _rng(sd * 31 + 17)
	var site := site_of(kind, sd)
	var e := _rr(rng, -60, 60)
	if site == SITE_SPUR:
		e = _rr(rng, 140, 210)
	elif site == SITE_HILL:
		e = -_rr(rng, 70, 140)
	elif int(p.get("coast", 0)) != 0:
		e = -_rr(rng, 90, 150)
	var sh := PackedInt32Array([e, _rr(rng, 10, 70), _r(rng, 1024), _rr(rng, 40, 100), _r(rng, 1024),
		_rr(rng, 20, 65), _r(rng, 1024), 0])
	var mean := 0
	for k in 32:
		mean += shape_pm(sh, k * 32)
	sh[7] = mean / 32 - 1000
	return sh


## Radius per mille at angle a of shape sh (1000 with no shape).
static func shape_pm(sh: PackedInt32Array, a: int) -> int:
	if sh.is_empty():
		return 1000
	var v := 1000 - sh[0] * FM.cos_a((2 * a) & 1023) / FM.TRIG_ONE
	v += sh[1] * FM.cos_a((a - sh[2]) & 1023) / FM.TRIG_ONE
	v += sh[3] * FM.cos_a((2 * a - sh[4]) & 1023) / FM.TRIG_ONE
	v += sh[5] * FM.cos_a((3 * a - sh[6]) & 1023) / FM.TRIG_ONE
	return clampi(v - sh[7], 700, 1200)


## Append an oppidum's gate funnel to the outline at angle phi: the mouth
## corners (with towers) on the oval and the inner corners, offset to one
## side by `skew` and one arm longer than the other; the gate goes in the
## inner edge. Returns the index of the inner left corner.
static func _funnel(vx: PackedInt32Array, vy: PackedInt32Array, vt: PackedInt32Array, cx: int, cy: int,
		ea: int, eb: int, ki: int, kd: int, phi: int, dlt: int, depth: int, skew: int, gw: int,
		mouth_r: int, sh: PackedInt32Array = PackedInt32Array(), rmax: int = 1 << 20) -> int:
	var ra := _opp_r(ea, eb, (phi - dlt) & 1023, ki, kd, sh, rmax)
	var rb := _opp_r(ea, eb, (phi + dlt) & 1023, ki, kd, sh, rmax)
	var rm := _opp_r(ea, eb, phi, ki, kd, sh, rmax)
	var mx := cx + FM.cos_a(phi) * rm / FM.TRIG_ONE
	var my := cy + FM.sin_a(phi) * rm / FM.TRIG_ONE
	var ux := -FM.cos_a(phi)
	var uy := -FM.sin_a(phi)
	var lx := -FM.sin_a(phi)
	var ly := FM.cos_a(phi)
	vx.append(cx + FM.cos_a((phi - dlt) & 1023) * ra / FM.TRIG_ONE)
	vy.append(cy + FM.sin_a((phi - dlt) & 1023) * ra / FM.TRIG_ONE)
	vt.append(mouth_r)
	var da := depth + skew / 2
	var db := depth - skew / 2
	var idx := vx.size()
	vx.append(mx + (ux * da - lx * (gw / 2 - skew)) / FM.TRIG_ONE)
	vy.append(my + (uy * da - ly * (gw / 2 - skew)) / FM.TRIG_ONE)
	vt.append(0)
	vx.append(mx + (ux * db + lx * (gw / 2 + skew)) / FM.TRIG_ONE)
	vy.append(my + (uy * db + ly * (gw / 2 + skew)) / FM.TRIG_ONE)
	vt.append(0)
	vx.append(cx + FM.cos_a((phi + dlt) & 1023) * rb / FM.TRIG_ONE)
	vy.append(cy + FM.sin_a((phi + dlt) & 1023) * rb / FM.TRIG_ONE)
	vt.append(mouth_r)
	return idx


## Cut a polygon by the line y >= y0 + slope (x - cx) / 1000 (Sutherland-
## Hodgman, integers). Returns [vx, vy, vt, on the line (per vertex),
## funnel index moved]. Vertices closer than 6 m are merged.
static func _clip(vx: PackedInt32Array, vy: PackedInt32Array, vt: PackedInt32Array, cx: int, y0: int,
		slope: int, funnel: int) -> Array:
	var n := vx.size()
	var ox := PackedInt32Array()
	var oy := PackedInt32Array()
	var ot := PackedInt32Array()
	var ol := PackedInt32Array()
	var nf := -1
	for k in n:
		var k2 := (k + 1) % n
		var fp := (vy[k] - y0) * 1000 - slope * (vx[k] - cx)
		var fq := (vy[k2] - y0) * 1000 - slope * (vx[k2] - cx)
		if fp >= 0:
			if k == funnel:
				nf = ox.size()
			ox.append(vx[k])
			oy.append(vy[k])
			ot.append(vt[k])
			ol.append(1 if fp < 1000 else 0)
		if (fp >= 0) != (fq >= 0):
			ox.append(vx[k] + (vx[k2] - vx[k]) * fp / (fp - fq))
			oy.append(vy[k] + (vy[k2] - vy[k]) * fp / (fp - fq))
			ot.append(-1)
			ol.append(1)
	# Merge near neighbours (keep the first; "on the line" if either was).
	var mx := PackedInt32Array()
	var my := PackedInt32Array()
	var mt := PackedInt32Array()
	var ml := PackedInt32Array()
	var mf := -1
	for k in ox.size():
		var last := mx.size() - 1
		if last >= 0 and FM.approx_len(ox[k] - mx[last], oy[k] - my[last]) < 6 and k != nf and k != nf + 1:
			ml[last] = ml[last] | ol[k]
			continue
		if k == nf:
			mf = mx.size()
		mx.append(ox[k])
		my.append(oy[k])
		mt.append(ot[k])
		ml.append(ol[k])
	if mx.size() >= 3 and FM.approx_len(mx[0] - mx[mx.size() - 1], my[0] - my[my.size() - 1]) < 6 \
			and mf != mx.size() - 1:
		ml[0] = ml[0] | ml[ml.size() - 1]
		mx.resize(mx.size() - 1)
		my.resize(my.size() - 1)
		mt.resize(mt.size() - 1)
		ml.resize(ml.size() - 1)
	return [mx, my, mt, ml, mf]


## A settlement of one of the cultures' plans (see the header).
static func _city_plan(p: Dictionary, kind: int, w_m: int, h_m: int, out: Dictionary, excl: Array,
		hgt: Dictionary = {}, pal: int = PAL_PLAIN) -> Dictionary:
	var level: int = p["level"]
	var walls: int = p["walls"]
	var plan: int = p["plan"]
	var coast: int = p["coast"]
	var o := plan_outline(p, kind, w_m, 0 if hgt.is_empty() else 1)
	var rng: PackedInt32Array = o["rng"]
	var cx: int = o["cx"]
	var cy: int = o["cy"]
	var r0: int = o["r0"]
	var rmax := r0 * 112 / 100
	var site: int = o["site"]
	var ow := w_m / 2
	var oh := h_m / 2
	var nc := ow * oh
	var obs := PackedByteArray()
	obs.resize(nc)
	obs.fill(C_OPEN)
	var inside := PackedByteArray()
	inside.resize(nc)
	inside.fill(0)
	var keep := PackedByteArray()
	keep.resize(nc)
	keep.fill(0)
	var occ := PackedByteArray()
	occ.resize(nc)
	occ.fill(0)
	var t: int = o["t"]
	var pp: int = WALL_P[walls]
	var inner := maxi(t - pp - WALK_W, 0)
	var wall_h: int = WALL_H[walls]
	var tow_r: int = o["tow_r"]
	var trg: int = o["trg"]
	var sq := 1 if plan == PLAN_CASTRUM or plan == PLAN_PUNIC else 0
	var hs: int = PLAZA_HS[level]
	var msw: int = [3, 4, 4][level]
	var vx: PackedInt32Array = o["vx"]
	var vy: PackedInt32Array = o["vy"]
	var vt: PackedInt32Array = o["vt"]
	var esea: PackedInt32Array = o["esea"]
	var nv := vx.size()
	var px: int = o["px"]
	var py: int = o["py"]
	var cp: PackedInt32Array = o["cp"]
	var gate_jit: Array = o["gate_jit"]
	_fill_poly(inside, ow, oh, vx, vy)
	var ed := _edges(vx, vy, cx, cy, false)
	var en_x: PackedInt32Array = ed["nx"]
	var en_y: PackedInt32Array = ed["ny"]
	var ee_x: PackedInt32Array = ed["ex"]
	var ee_y: PackedInt32Array = ed["ey"]
	var elen: PackedInt32Array = ed["len"]
	# ---- gates: the main gate facing the attackers, then the others.
	var gates: Array = []
	if walls > 0:
		var used := {}
		var funnel: int = o["funnel"]
		if plan == PLAN_OPPIDUM and funnel >= 0:
			gates.append(_mk_gate(vx, vy, ed, funnel, elen[funnel] / 2, GATE_HW, trg, t, 1, 0, 0))
			used[funnel] = true
		var wants: Array = o["g_want"]
		for gi in wants.size():
			var want: int = wants[gi]
			var main := gates.is_empty()
			var postern := site == SITE_SPUR and not main
			var hw := POSTERN_HW if postern else GATE_HW
			var gtr := 0 if postern else trg
			var best := -1
			# Facing its way with towers; else further round; else without
			# towers; the main gate anywhere on the land side.
			for attempt in 4:
				var maxd: int = [200, 330, 330, 512][attempt]
				if attempt >= 2:
					gtr = 0
				if attempt == 3 and not main:
					break
				var best_d := 0
				for k in nv:
					if used.has(k) or esea[k] != 0 or elen[k] < 2 * (hw + 2 * gtr) + 6:
						continue
					var na := FM.atan2_a(en_y[k], en_x[k])
					var d := absi(FM.angle_diff(na, want))
					if d > maxd:
						continue
					if plan != PLAN_CASTRUM and (used.has((k + 1) % nv) or used.has((k + nv - 1) % nv)):
						d += 200
					if best < 0 or d < best_d:
						best = k
						best_d = d
				if best >= 0:
					break
			if best < 0:
				continue
			used[best] = true
			var l := elen[best]
			var room := maxi(l / 2 - hw - 2 * gtr - 3, 0)
			var along := l / 2 + clampi(int(gate_jit[gi]) * l / 1600, -room, room)
			if plan == PLAN_CASTRUM:
				# On the line of the forum's main streets.
				along = clampi(((px - vx[best]) * ee_x[best] + (py - vy[best]) * ee_y[best]) / FM.TRIG_ONE,
					l / 2 - room, l / 2 + room)
			gates.append(_mk_gate(vx, vy, ed, best, along, hw, gtr, t, 1 if main else 0, 1 if postern else 0, 0))
	var n_outer := gates.size()
	# ---- walls, towers, gates.
	var towers: Array = []
	var cit := {}
	var cit_in := PackedByteArray()
	if walls > 0:
		_wall_band(obs, keep, inside, ow, oh, vx, vy, t, pp, inner)
		for k in nv:
			if vt[k] > 0:
				var dir_k := FM.atan2_a(ee_y[k], ee_x[k])
				if sq != 0:
					_square(obs, ow, oh, vx[k], vy[k], vt[k], dir_k, C_TOWER)
				else:
					_disc(obs, ow, oh, vx[k], vy[k], vt[k], C_TOWER)
				towers.append([vx[k], vy[k], vt[k], sq, dir_k])
		# Interval towers on the land side (bastions: the walkway runs past).
		var tsp: int = o["tsp"]
		if tsp > 0:
			for k in nv:
				if esea[k] != 0:
					continue
				var a0 := maxi(vt[k], t / 2) + tow_r + 3
				var a1 := elen[k] - maxi(vt[(k + 1) % nv], t / 2) - tow_r - 3
				var nseg := (a1 - a0) / tsp
				if nseg < 1:
					continue
				for q in range(1, nseg + 1):
					var al := a0 + (a1 - a0) * q / (nseg + 1)
					var clear := true
					for gd in gates:
						if int(gd["edge"]) == k and absi(al - int(gd["along"])) < int(gd["hw"]) + 2 * int(gd["tr"]) + tow_r + 3:
							clear = false
					if not clear:
						continue
					var bx := vx[k] + (ee_x[k] * al + en_x[k] * (t / 2)) / FM.TRIG_ONE
					var by := vy[k] + (ee_y[k] * al + en_y[k] * (t / 2)) / FM.TRIG_ONE
					var dir_e := FM.atan2_a(ee_y[k], ee_x[k])
					_bastion(obs, inside, ow, oh, bx, by, tow_r - 1, dir_e, sq)
					towers.append([bx, by, tow_r - 1, sq, dir_e])
		for g in gates.size():
			_gate_raster(obs, keep, ow, oh, gates[g], g, ed, t, sq, towers)
		# The citadel (acropolis / Byrsa): its own wall ring with one gate.
		var cv: Vector3i = o["cit"]
		if cv.z > 0:
			var cjit: Array = o["cit_jit"]
			var cvx := PackedInt32Array()
			var cvy := PackedInt32Array()
			for k in CIT_N:
				var ca := (k * 1024 / CIT_N + 40) & 1023
				var cr := cv.z + int(cjit[k])
				cvx.append(cv.x + FM.cos_a(ca) * cr / FM.TRIG_ONE)
				cvy.append(cv.y + FM.sin_a(ca) * cr / FM.TRIG_ONE)
			cit_in.resize(nc)
			cit_in.fill(0)
			_fill_poly(cit_in, ow, oh, cvx, cvy)
			var ced := _edges(cvx, cvy, cv.x, cv.y, false)
			_wall_band(obs, keep, cit_in, ow, oh, cvx, cvy, t, pp, inner)
			_keep_disc(keep, ow, oh, cv.x, cv.y, cv.z + t / 2 + RING_W)
			for c in nc:
				if cit_in[c] != 0 and obs[c] == C_OPEN:
					keep[c] = 1
			# Its gate faces the agora; towers at the other corners.
			var want_c := FM.atan2_a(py - cv.y, px - cv.x)
			var cbest := 0
			var cbd := 1 << 20
			var cnx: PackedInt32Array = ced["nx"]
			var cny: PackedInt32Array = ced["ny"]
			var clen: PackedInt32Array = ced["len"]
			for k in CIT_N:
				var dd := absi(FM.angle_diff(FM.atan2_a(cny[k], cnx[k]), want_c))
				if dd < cbd:
					cbd = dd
					cbest = k
			var ctr := t / 2 + 1
			for k in CIT_N:
				if k == cbest or k == (cbest + 1) % CIT_N:
					continue
				var dk := FM.atan2_a((ced["ey"] as PackedInt32Array)[k], (ced["ex"] as PackedInt32Array)[k])
				if sq != 0:
					_square(obs, ow, oh, cvx[k], cvy[k], ctr, dk, C_TOWER)
				else:
					_disc(obs, ow, oh, cvx[k], cvy[k], ctr, C_TOWER)
				towers.append([cvx[k], cvy[k], ctr, sq, dk])
			var cg := _mk_gate(cvx, cvy, ced, cbest, clen[cbest] / 2, GATE_HW, 0, t, 0, 0, 1)
			gates.append(cg)
			_gate_raster(obs, keep, ow, oh, cg, gates.size() - 1, ced, t, sq, towers)
			_keep_disc(keep, ow, oh, int(cg["ox"]), int(cg["oy"]), 8)
			var cpoly := PackedInt32Array()
			for k in CIT_N:
				cpoly.append(cvx[k])
				cpoly.append(cvy[k])
			cit = {"x": cv.x, "y": cv.y, "rc": cv.z, "poly": cpoly, "gate": gates.size() - 1,
				"ced": ced, "cvx": cvx, "cvy": cvy}
	# ---- streets and the agora.
	var streets: Array = []
	var mouths: Array = []
	var extra := PackedInt32Array()   # more street-graph nodes (x, y pairs)
	var lane_j: Array = []
	for k in 12:
		lane_j.append(_rr(rng, -14, 14))
	if walls > 0:
		for g in n_outer:
			var gd: Dictionary = gates[g]
			if plan == PLAN_OPPIDUM:
				_lane(streets, extra, int(gd["ix"]), int(gd["iy"]), px, py, msw, int(lane_j[g * 2]), int(lane_j[g * 2 + 1]))
			else:
				streets.append([int(gd["ix"]), int(gd["iy"]), px, py, msw])
		if not cit.is_empty():
			var cgd: Dictionary = gates[int(cit["gate"])]
			streets.append([int(cgd["ox"]), int(cgd["oy"]), px, py, msw])
	else:
		var dirs: Array = [256, 512, 0, 768]
		for k in (3 if level == 0 else 4):
			var a: int = dirs[k]
			var l := r0 * 135 / 100
			var ex := cx + FM.cos_a(a) * l / FM.TRIG_ONE
			var ey := cy + FM.sin_a(a) * l / FM.TRIG_ONE
			if coast != 0 and ey < shore_y(cp, ex) + 12:
				continue
			if plan == PLAN_OPPIDUM:
				_lane(streets, extra, px, py, ex, ey, msw, int(lane_j[k * 2]), int(lane_j[k * 2 + 1]))
			else:
				streets.append([px, py, ex, ey, msw])
			mouths.append([ex, ey, a])
	if plan == PLAN_OPPIDUM:
		# A few more lanes out from the open middle.
		for k in 2:
			var a2 := (int(lane_j[8 + k]) * 30 + k * 512 + 128) & 1023
			var l2 := r0 * 70 / 100
			_lane(streets, extra, px, py, cx + FM.cos_a(a2) * l2 / FM.TRIG_ONE, cy + FM.sin_a(a2) * l2 / FM.TRIG_ONE,
				2, int(lane_j[10 + k]), -int(lane_j[10 + k]))
	for s in streets:
		_keep_seg(keep, ow, oh, s[0], s[1], s[2], s[3], s[4])
	var ahs := hs * 13 / 10 if plan == PLAN_OPPIDUM else hs
	_keep_rect(keep, ow, oh, px - ahs, py - ahs, px + ahs, py + ahs)
	# ---- landmarks, then houses.
	var buildings: Array = []
	var pieces: Array = []
	var tpg := tp_geom(p)
	var lm := _landmarks(p, px, py, ahs, msw, gates, cx, cy, r0, true)
	if not tpg.is_empty():
		_tp_rome_marks(tpg, lm, pieces, inside, keep, occ, obs, ow, oh, cx, cy, int(p["owner"]), cit, t, str(o["tp_cit"]), walls,
			px, py, ahs)
	for b in lm:
		var a: Array = b
		if int(a[0]) == B_PIECE or _rect_free(inside, keep, occ, ow, oh, a[1], a[2], a[3], a[4]):
			_mark_rect(occ, ow, oh, a[1], a[2], a[3], a[4])
			buildings.append([a[1], a[2], a[3], a[4], a[0], a[5], SH_RECT])
	var enclosed := (plan == PLAN_OPPIDUM and level <= 1) or level == 0
	var fdepth: int = o["field_depth"]
	var built_sc := r0 * 1000 / maxi(r0 - fdepth, 20) if enclosed else 1000
	var hb := {"p": p, "inside": inside, "keep": keep, "occ": occ, "obs": obs, "ow": ow, "oh": oh,
		"cx": cx, "cy": cy, "sc": built_sc, "pct": mini(BUILT_PCT[level] + int(o["built_extra"]), 96),
		"buildings": buildings, "extra": extra, "level": level}
	if plan == PLAN_CASTRUM:
		_houses_grid(hb, rng, px, py, int(o["blk_w"]), int(o["blk_s"]), msw)
	elif plan == PLAN_OPPIDUM:
		_houses_round(hb, rng, cx, cy, r0)
	else:
		var two := plan == PLAN_POLIS
		_houses_lattice(hb, rng, px, py, int(o["lat_a"]), int(o["blk_w"]), int(o["blk_l"]), int(o["blk_s"]),
			int(o["seam"]), 1 if two else 0)
		if two:
			_houses_lattice(hb, rng, px, py, int(o["lat_b"]), int(o["blk_w"]), int(o["blk_l"]), int(o["blk_s"]),
				int(o["seam"]), -1)
	for b in buildings:
		var a: Array = b
		if int(a[6]) == SH_RECT:
			_set_rect(obs, ow, oh, a[0], a[1], a[2], a[3], C_BUILDING)
	# ---- vegetation bits.
	var veg: PackedByteArray = out["veg"]
	var vw: int = out["vw"]
	var vh: int = out["vh"]
	for j in vh:
		for i in vw:
			var oc := mini(j * 2 + 1, oh - 1) * ow + mini(i * 2 + 1, ow - 1)
			if inside[oc] != 0:
				veg[j * vw + i] |= V_URBAN
	for s in streets:
		_veg_seg(veg, vw, vh, s[0], s[1], s[2], s[3], s[4], V_ROAD)
	for j in range(maxi((py - ahs) / 4, 0), mini((py + ahs) / 4 + 1, vh)):
		for i in range(maxi((px - ahs) / 4, 0), mini((px + ahs) / 4 + 1, vw)):
			veg[j * vw + i] |= V_PLAZA
	var post: Array = []
	# Enclosed fields: gardens, pens and a few orchards between the wall and
	# the houses (12 m patches, from the seed).
	if enclosed:
		var fseed := int(p["seed"]) * 2654435761
		for j in vh:
			for i in vw:
				var xm := i * 4 + 2
				var ym := j * 4 + 2
				var oc := mini(ym / 2, oh - 1) * ow + mini(xm / 2, ow - 1)
				if inside[oc] == 0 or keep[oc] != 0 or occ[oc] != 0 or obs[oc] != C_OPEN:
					continue
				if _built_ok(hb, xm, ym):
					continue
				var pid := ((xm / 12) * 7919 + (ym / 12) * 104729 + fseed) & 0x7FFFFFFF
				pid = ((pid ^ (pid >> 13)) * 0x5bd1e995) & 0x7FFFFFFF
				var kind_f := (pid >> 7) % 10
				if kind_f <= 6:
					veg[j * vw + i] |= V_FIELD
				elif kind_f <= 8:
					post.append([xm - 2, ym - 2, xm + 2, ym + 2, 1])
	# ---- wall walkways and stairs.
	var segs: Array = []
	if walls > 0:
		var cut := PackedInt32Array()
		cut.resize(nv)
		for k in nv:
			cut[k] = vt[k] + 1 if vt[k] > 0 else t / 2 + 2
		segs = _segments(vx, vy, ed, gates, cut, t, pp, inner, esea, 0, 0)
		_stairs(obs, inside, ow, oh, segs, t, inner)
		if not cit.is_empty():
			var ccut := PackedInt32Array()
			ccut.resize(CIT_N)
			ccut.fill(t / 2 + 2)
			var cnos := PackedInt32Array()
			cnos.resize(CIT_N)
			cnos.fill(0)
			var csegs := _segments(cit["cvx"], cit["cvy"], cit["ced"], gates, ccut, t, pp, inner, cnos, SEG_CIT, 1)
			_stairs(obs, cit_in, ow, oh, csegs, t, inner)
			segs.append_array(csegs)
	# ---- outside: fields, the approach, ditch, sea.
	var mg: Dictionary = gates[0] if n_outer > 0 else {"x": cx, "y": cy + rmax, "ix": cx, "iy": cy + r0 * 3 / 4}
	var gate_y := (int(mg["y"]) + t / 2) if walls > 0 else cy + rmax
	var att_y := gate_y + APPROACH
	var att_x: int = int(mg["x"]) if walls > 0 else cx
	var fields: Array = []
	var nf := 4 + _r(rng, 4)
	for k in 8:
		var a := _r(rng, 1024)
		var dist := rmax + 35 + _r(rng, 90)
		var fw := 2 * _rr(rng, 10, 20)
		var fh := 2 * _rr(rng, 8, 16)
		var kind_v := 1 + _r(rng, 2)
		if k >= nf or level == 2 or walls >= 2:
			continue
		var fx := cx + FM.cos_a(a) * dist / FM.TRIG_ONE
		var fy := cy + FM.sin_a(a) * dist / FM.TRIG_ONE
		if (absi(fx - att_x) < 50 + fw / 2 and fy > cy) or fy + fh / 2 > att_y - 30:
			continue
		if fx - fw / 2 < 4 or fy - fh / 2 < 4 or fx + fw / 2 > w_m - 4:
			continue
		if coast != 0 and fy - fh / 2 < shore_y(cp, fx) + 8:
			continue
		fields.append([fx - fw / 2, fy - fh / 2, fx + fw / 2, fy + fh / 2, kind_v])
	for f in fields:
		var a: Array = f
		if int(a[4]) == 1:
			post.append([a[0], a[1], a[2], a[3], 1])
		else:
			for j in range(maxi(int(a[1]) / 4, 0), mini(int(a[3]) / 4 + 1, vh)):
				for i in range(maxi(int(a[0]) / 4, 0), mini(int(a[2]) / 4 + 1, vw)):
					veg[j * vw + i] |= V_FIELD
	if site == SITE_PLAIN:
		# A straight road out of the main gate, orchards either side of it.
		_veg_seg(veg, vw, vh, att_x, gate_y, att_x, mini(att_y + 60, h_m - 4), 2, V_ROAD)
		var oy0 := gate_y + (60 if walls >= 2 else 35)
		var oy1 := att_y - 40
		if oy1 - oy0 >= 16:
			post.append([att_x - 40, oy0, att_x - 14, oy1, 1])
			post.append([att_x + 14, oy0, att_x + 40, oy1, 1])
	var ditch := 0
	# (Not round an oppidum: the ditch would run into its funnel and leave
	# the attackers one causeway under fire from both arms.)
	if site == SITE_PLAIN and walls == 3 and plan != PLAN_OPPIDUM:
		ditch = 1
		_ditch(obs, inside, ow, oh, vx, vy, esea, gates, n_outer, t / 2 + tow_r + DITCH_GAP, t / 2 + tow_r + DITCH_GAP + DITCH_W)
		var d_out := t / 2 + tow_r + DITCH_GAP + DITCH_W + 8
		for k in nv:
			if esea[k] != 0:
				continue
			var steps := maxi((elen[k] + 19) / 20, 1)
			for s in range(0, steps + 1):
				var al := elen[k] * s / steps
				extra.append(vx[k] + (ee_x[k] * al + en_x[k] * d_out) / FM.TRIG_ONE)
				extra.append(vy[k] + (ee_y[k] * al + en_y[k] * d_out) / FM.TRIG_ONE)
		for g in n_outer:
			var gd: Dictionary = gates[g]
			var gdir: int = gd["dir"]
			extra.append(int(gd["x"]) + FM.cos_a(gdir) * (d_out + 4) / FM.TRIG_ONE)
			extra.append(int(gd["y"]) + FM.sin_a(gdir) * (d_out + 4) / FM.TRIG_ONE)
	var sea := {}
	if coast != 0:
		for i in ow:
			var sy := shore_y(cp, i * 2 + 1)
			for j in range(0, mini((sy - 1 + 1) / 2, oh)):
				var c := j * ow + i
				if obs[c] == C_OPEN:
					obs[c] = C_WATER
		for i in vw:
			var sy2 := shore_y(cp, i * 4 + 2)
			for j in range(0, mini((sy2 - 2 + 3) / 4, vh)):
				veg[j * vw + i] |= V_WATER
		sea = _harbour(o, vx, vy, ed, esea, t, w_m, h_m)
	if ditch != 0:
		for j in vh:
			for i in vw:
				var oc2 := mini(j * 2 + 1, oh - 1) * ow + mini(i * 2 + 1, ow - 1)
				if obs[oc2] == C_DITCH:
					veg[j * vw + i] |= V_DITCH
	# ---- landforms round the settlement (slice 2d): cliffs on its hill's
	# or spur's steep flanks, outcrops, sea cliffs along a rocky shore; clear
	# of the walls' reach, the ditch, the approach, the attackers' ground,
	# the fields and orchards.
	if not hgt.is_empty():
		var reach := t / 2 + tow_r + 18 if walls > 0 else 16
		if ditch != 0:
			reach = t / 2 + tow_r + DITCH_GAP + DITCH_W + 14
		var avoid: Array = []
		for f in fields:
			avoid.append(f)
		for r in post:
			avoid.append(r)
		var lctx := {"w_m": w_m, "h_m": h_m, "kind": kind, "pal": pal, "seed": int(p["seed"]) * 7 + 5,
			"hgt": hgt, "obs": obs, "avoid": avoid, "ref": Vector2i(att_x, mini(att_y + 30, h_m - 8)),
			"excl": [[att_x - 45, cy, att_x + 45, att_y + 120], [w_m * 10 / 100, att_y - 20, w_m * 90 / 100, h_m]],
			"poly_x": vx, "poly_y": vy, "poly_clr": reach}
		if walls == 0:
			lctx["open_c"] = Vector2i(cx, cy)
			lctx["open_r"] = r0 * 140 / 100
		if coast != 0:
			lctx["shore"] = cp
			lctx["sea_cliffs"] = 1 if site != SITE_PLAIN or pal == PAL_ROCKY else 0
			lctx["sea_skip"] = [cx - rmax - 40, cx + rmax + 40]
		var ld := Land.place(lctx)
		var lc: PackedByteArray = ld["cells"]
		for c in lc.size():
			if lc[c] != 0 and obs[c] == C_OPEN:
				obs[c] = lc[c]
		extra.append_array(ld["nodes"])
		out["land_raw"] = ld
	excl.append([cx - rmax - 25, cy - rmax - 25, cx + rmax + 25, cy + rmax + 25])
	if walls >= 2:
		excl.append([cx - rmax - 60, cy - rmax - 60, cx + rmax + 60, cy + rmax + 60])
	excl.append([att_x - 40, cy, att_x + 40, att_y + 120])
	excl.append([w_m * 10 / 100, att_y - 20, w_m * 90 / 100, h_m])
	# ---- street graph.
	if not cit.is_empty():
		var ccx: int = cit["x"]
		var ccy: int = cit["y"]
		extra.append(ccx)
		extra.append(ccy)
		var rr := int(cit["rc"]) + t / 2 + 4
		for k in 8:
			var a := k * 128
			extra.append(ccx + FM.cos_a(a) * rr / FM.TRIG_ONE)
			extra.append(ccy + FM.sin_a(a) * rr / FM.TRIG_ONE)
	var nav_nodes := _nav_graph(obs, ow, oh, w_m, h_m, vx, vy, en_x, en_y, ee_x, ee_y, elen, gates,
		cx, cy, r0, t, tow_r, px, py, ahs, streets, PackedInt32Array(), PackedInt32Array(), inside, walls, extra)
	out["obs"] = obs
	out["ow"] = ow
	out["oh"] = oh
	out["obs_on"] = 1
	out["city_on"] = 1
	var poly := PackedInt32Array()
	for k in nv:
		poly.append(vx[k])
		poly.append(vy[k])
	var plaza: Array = [px, py, hs, hs + CAPTURE_EXTRA]
	if not cit.is_empty():
		var chs := maxi(int(cit["rc"]) - t / 2 - 3, 6)
		plaza = [int(cit["x"]), int(cit["y"]), chs, chs + CAPTURE_EXTRA]
		cit.erase("ced")
		cit.erase("cvx")
		cit.erase("cvy")
	var lay := {"cx": cx, "cy": cy, "r0": r0, "level": level, "walls": walls, "def": int(p["def"]),
		"seed": int(p["seed"]), "t": t, "pp": pp, "inner": inner, "wall_h_m": wall_h,
		"build_h_m": BUILD_H[level], "poly": poly, "gates": gates, "towers": towers,
		"plaza": plaza, "agora": [px, py, ahs], "cit": cit,
		"streets": streets, "mouths": mouths, "buildings": buildings,
		"fields": fields, "segs": segs, "att_x": att_x, "att_y": att_y, "nav": nav_nodes,
		"gate_hp": GATE_HP[walls], "plan": plan, "site": site, "coast": coast, "ditch": ditch,
		"sea": sea, "palisade": 1 if level == 0 and walls > 0 else 0, "enclosed": 1 if enclosed else 0,
		"founder": int(p["founder"]), "owner": int(p["owner"]), "banner": int(p["banner"]),
		"post_veg": post, "pieces": pieces, "tp": 0 if tpg.is_empty() else 1}
	out["city"] = lay
	return lay


## A lane from a to b bent twice sideways (j1, j2 metres): three street
## pieces, its bends added to the street graph.
static func _lane(streets: Array, extra: PackedInt32Array, ax: int, ay: int, bx: int, by: int, w: int,
		j1: int, j2: int) -> void:
	var dx := bx - ax
	var dy := by - ay
	var l := maxi(FM.isqrt(dx * dx + dy * dy), 1)
	var nx := -dy * 1000 / l
	var ny := dx * 1000 / l
	var x1 := ax + dx / 3 + nx * j1 / 1000
	var y1 := ay + dy / 3 + ny * j1 / 1000
	var x2 := ax + dx * 2 / 3 + nx * j2 / 1000
	var y2 := ay + dy * 2 / 3 + ny * j2 / 1000
	streets.append([ax, ay, x1, y1, w])
	streets.append([x1, y1, x2, y2, w])
	streets.append([x2, y2, bx, by, w])
	extra.append(x1)
	extra.append(y1)
	extra.append(x2)
	extra.append(y2)


## A house spot lies in the built-up part (not in an enclosure's fields).
static func _built_ok(hb: Dictionary, x: int, y: int) -> bool:
	var sc: int = hb["sc"]
	if sc == 1000:
		return true
	var cx: int = hb["cx"]
	var cy: int = hb["cy"]
	var qx := cx + (x - cx) * sc / 1000
	var qy := cy + (y - cy) * sc / 1000
	var ow: int = hb["ow"]
	var oh: int = hb["oh"]
	if qx < 0 or qy < 0 or qx / 2 >= ow or qy / 2 >= oh:
		return false
	return (hb["inside"] as PackedByteArray)[(qy / 2) * ow + qx / 2] != 0


## Castrum: square insulae on a grid whose main streets cross at the forum.
static func _houses_grid(hb: Dictionary, rng: PackedInt32Array, px: int, py: int, bw: int, sw: int, msw: int) -> void:
	var per := bw + sw
	var kk := EXT / per + 1
	var inside: PackedByteArray = hb["inside"]
	var keep: PackedByteArray = hb["keep"]
	var occ: PackedByteArray = hb["occ"]
	var ow: int = hb["ow"]
	var oh: int = hb["oh"]
	var pct: int = hb["pct"]
	var extra: PackedInt32Array = hb["extra"]
	var blds: Array = hb["buildings"]
	for jj in range(-kk, kk):
		var y0 := py + jj * per + (msw if jj == 0 else sw / 2)
		var y1 := py + (jj + 1) * per - (msw if jj == -1 else sw / 2)
		for ii in range(-kk, kk):
			var x0 := px + ii * per + (msw if ii == 0 else sw / 2)
			var x1 := px + (ii + 1) * per - (msw if ii == -1 else sw / 2)
			var cxs := px + ii * per
			var cys := py + jj * per
			if cxs >= 0 and cys >= 0 and cxs / 2 < ow and cys / 2 < oh and inside[(cys / 2) * ow + cxs / 2] != 0:
				extra.append(cxs)
				extra.append(cys)
			# (Lots of about 10 m, counted on the insula as it was before its streets were widened (2026-11-20), so an
			# insula keeps its lots, each a little narrower.)
			var ow0 := sw - CASTRUM_WIDEN
			var nxl := maxi((per - (msw if ii == 0 else ow0 / 2) - (msw if ii == -1 else ow0 / 2) + 3) / 10, 1)
			var nyl := maxi((per - (msw if jj == 0 else ow0 / 2) - (msw if jj == -1 else ow0 / 2) + 3) / 10, 1)
			for ly in nyl:
				for lx in nxl:
					var roll := _r(rng, 100)
					# (A metre off the street; inside an insula (2026-11-20: was 2 m all round) a metre between the houses
					# across x and none across y: rows of houses back to back, the insula's cover kept with its streets wider.)
					var lx0 := x0 + (x1 - x0) * lx / nxl + (1 if lx == 0 else 0)
					var lx1 := x0 + (x1 - x0) * (lx + 1) / nxl - 1
					var ly0 := y0 + (y1 - y0) * ly / nyl + (1 if ly == 0 else 0)
					var ly1 := y0 + (y1 - y0) * (ly + 1) / nyl - (1 if ly == nyl - 1 else 0)
					if roll >= pct or lx1 - lx0 < 4 or ly1 - ly0 < 4:
						continue
					if not _built_ok(hb, (lx0 + lx1) / 2, (ly0 + ly1) / 2):
						continue
					if _rect_free(inside, keep, occ, ow, oh, lx0, ly0, lx1, ly1):
						_mark_rect(occ, ow, oh, lx0, ly0, lx1, ly1)
						var hst := _house_style(hb["p"], inside, ow, oh, hb["cx"], hb["cy"], (lx0 + lx1) / 2, (ly0 + ly1) / 2)
						blds.append([lx0, ly0, lx1, ly1, B_HOUSE, hst, SH_RECT])


## Polis / punic: a grid of blocks turned by `ang` round the agora (lots of
## about 10 m, two rows to a block); `side` +1 / -1 keeps only the lots on
## that side of the seam through the agora (a polis's two grids), 0 all.
static func _houses_lattice(hb: Dictionary, rng: PackedInt32Array, px: int, py: int, ang: int, bw: int, bl: int,
		sw: int, seam: int, side: int) -> void:
	var c := FM.cos_a(ang & 1023)
	var s := FM.sin_a(ang & 1023)
	var pw := bw + sw
	var pl := bl + sw
	var ki := EXT / pw + 2
	var kj := EXT / pl + 2
	var inside: PackedByteArray = hb["inside"]
	var keep: PackedByteArray = hb["keep"]
	var occ: PackedByteArray = hb["occ"]
	var obs: PackedByteArray = hb["obs"]
	var ow: int = hb["ow"]
	var oh: int = hb["oh"]
	var pct: int = hb["pct"]
	var extra: PackedInt32Array = hb["extra"]
	var blds: Array = hb["buildings"]
	var snx := FM.cos_a(seam & 1023)
	var sny := FM.sin_a(seam & 1023)
	var w2 := func(lx: int, ly: int) -> Vector2i:
		return Vector2i(px + (lx * c - ly * s) / FM.TRIG_ONE, py + (lx * s + ly * c) / FM.TRIG_ONE)
	for jj in range(-kj, kj):
		for ii in range(-ki, ki):
			var cr: Vector2i = w2.call(ii * pw, jj * pl)
			if cr.x >= 0 and cr.y >= 0 and cr.x / 2 < ow and cr.y / 2 < oh and inside[(cr.y / 2) * ow + cr.x / 2] != 0:
				if side == 0 or ((cr.x - px) * snx + (cr.y - py) * sny) * side >= 0:
					extra.append(cr.x)
					extra.append(cr.y)
			var bx0 := ii * pw + sw / 2
			var by0 := jj * pl + sw / 2
			var nxl := 2
			var nyl := maxi(bl / 10, 1)
			for ly in nyl:
				for lx in nxl:
					var roll := _r(rng, 100)
					var jx := _r(rng, 3)
					var a0 := bx0 + bw * lx / nxl + 1
					var a1 := bx0 + bw * (lx + 1) / nxl - 1 - (jx if lx == 0 else 0)
					var b0 := by0 + bl * ly / nyl + 1
					var b1 := by0 + bl * (ly + 1) / nyl - 1
					if roll >= pct or a1 - a0 < 4 or b1 - b0 < 4:
						continue
					var mid: Vector2i = w2.call((a0 + a1) / 2, (b0 + b1) / 2)
					if side != 0 and ((mid.x - px) * snx + (mid.y - py) * sny) * side < 0:
						continue
					if not _built_ok(hb, mid.x, mid.y):
						continue
					var q0: Vector2i = w2.call(a0, b0)
					var q1: Vector2i = w2.call(a1, b0)
					var q2: Vector2i = w2.call(a1, b1)
					var q3: Vector2i = w2.call(a0, b1)
					var xs := PackedInt32Array([q0.x, q1.x, q2.x, q3.x])
					var ys := PackedInt32Array([q0.y, q1.y, q2.y, q3.y])
					var cells := _poly_cells(xs, ys, ow, oh)
					if cells.is_empty() or not _cells_free(cells, inside, keep, occ):
						continue
					for cc in cells:
						occ[cc] = 1
						obs[cc] = C_BUILDING
					var hst := _house_style(hb["p"], inside, ow, oh, hb["cx"], hb["cy"], mid.x, mid.y)
					blds.append([mini(mini(q0.x, q1.x), mini(q2.x, q3.x)), mini(mini(q0.y, q1.y), mini(q2.y, q3.y)),
						maxi(maxi(q0.x, q1.x), maxi(q2.x, q3.x)), maxi(maxi(q0.y, q1.y), maxi(q2.y, q3.y)),
						B_HOUSE, hst, SH_QUAD, q0.x, q0.y, q1.x, q1.y, q2.x, q2.y, q3.x, q3.y])


## Oppidum: round houses in clusters (fixed draws per cluster).
static func _houses_round(hb: Dictionary, rng: PackedInt32Array, cx: int, cy: int, r0: int) -> void:
	var inside: PackedByteArray = hb["inside"]
	var keep: PackedByteArray = hb["keep"]
	var occ: PackedByteArray = hb["occ"]
	var obs: PackedByteArray = hb["obs"]
	var ow: int = hb["ow"]
	var oh: int = hb["oh"]
	var pct: int = hb["pct"]
	var blds: Array = hb["buildings"]
	for k in 90:
		var ca := _r(rng, 1024)
		var cd := _rr(rng, 12, 104)
		var nh := _rr(rng, 4, 7)
		var ccx := cx + FM.cos_a(ca) * (R_LEVEL[2] * cd / 100) / FM.TRIG_ONE
		var ccy := cy + FM.sin_a(ca) * (R_LEVEL[2] * cd / 100) / FM.TRIG_ONE
		# Clusters are laid out for a city and pulled in for smaller levels.
		ccx = cx + (ccx - cx) * r0 / R_LEVEL[2]
		ccy = cy + (ccy - cy) * r0 / R_LEVEL[2]
		for h in 7:
			var hx := ccx + _rr(rng, -13, 13)
			var hy := ccy + _rr(rng, -13, 13)
			var hr := _rr(rng, 3, 5)
			var roll := _r(rng, 100)
			if h >= nh or roll >= pct + 4:
				continue
			if not _built_ok(hb, hx, hy):
				continue
			var pad := _octagon(hx, hy, hr + 1)
			var cells_pad := _poly_cells(pad[0], pad[1], ow, oh)
			if cells_pad.is_empty() or not _cells_free(cells_pad, inside, keep, occ):
				continue
			var body := _octagon(hx, hy, hr)
			for cc in _poly_cells(body[0], body[1], ow, oh):
				occ[cc] = 1
				obs[cc] = C_BUILDING
			var hst := _house_style(hb["p"], inside, ow, oh, cx, cy, hx, hy)
			blds.append([hx - hr, hy - hr, hx + hr, hy + hr, B_HOUSE, hst, SH_ROUND, hx, hy, hr])


static func _octagon(x: int, y: int, r: int) -> Array:
	var xs := PackedInt32Array()
	var ys := PackedInt32Array()
	for k in 8:
		var a := k * 128 + 64
		xs.append(x + FM.cos_a(a) * r / FM.TRIG_ONE)
		ys.append(y + FM.sin_a(a) * r / FM.TRIG_ONE)
	return [xs, ys]


## A coastal city's harbour (scenery: the rules see only the sea and the
## wall): a sea gate in the longest stretch of sea wall and a mole running
## out from it with an elbow; and where routed defenders leave the field
## (along the shore to either side edge).
static func _harbour(o: Dictionary, vx: PackedInt32Array, vy: PackedInt32Array, ed: Dictionary,
		esea: PackedInt32Array, t: int, w_m: int, h_m: int) -> Dictionary:
	var cp: PackedInt32Array = o["cp"]
	var en_x: PackedInt32Array = ed["nx"]
	var en_y: PackedInt32Array = ed["ny"]
	var ee_x: PackedInt32Array = ed["ex"]
	var ee_y: PackedInt32Array = ed["ey"]
	var elen: PackedInt32Array = ed["len"]
	var best := -1
	for k in vx.size():
		if esea[k] != 0 and elen[k] >= 24 and (best < 0 or elen[k] > elen[best]):
			best = k
	var yl := mini(shore_y(cp, 6) + 30, h_m - 8)
	var yr := mini(shore_y(cp, w_m - 6) + 30, h_m - 8)
	var sea := {"gate": [], "moles": [], "flee": [[6, yl], [w_m - 6, yr]]}
	if best < 0:
		return sea
	var l := elen[best]
	var al := l / 2 + clampi(int(o["sea_jit"]) * l / 600, -l / 4, l / 4)
	var gx := vx[best] + ee_x[best] * al / FM.TRIG_ONE
	var gy := vy[best] + ee_y[best] * al / FM.TRIG_ONE
	sea["gate"] = [gx, gy, FM.atan2_a(en_y[best], en_x[best])]
	var ml: int = o["mole_l"]
	var me: int = o["mole_e"]
	var nx := en_x[best]
	var ny := en_y[best]
	var ex := ee_x[best]
	var ey := ee_y[best]
	var b0x := gx + nx * (t / 2) / FM.TRIG_ONE
	var b0y := gy + ny * (t / 2) / FM.TRIG_ONE
	var m1 := _quad_along(b0x, b0y, nx, ny, ex, ey, ml, 4)
	var b1x := b0x + nx * (ml - 4) / FM.TRIG_ONE
	var b1y := b0y + ny * (ml - 4) / FM.TRIG_ONE
	var sgn := 1 if me > 0 else -1
	var m2 := _quad_along(b1x, b1y, ex * sgn, ey * sgn, nx, ny, absi(me), 4)
	sea["moles"] = [m1, m2]
	return sea


## A strip from (x, y) `len` metres along unit (ux, uy) (Q12), `hw` metres
## either side (across (vx2, vy2)): 4 corners as 8 ints.
static func _quad_along(x: int, y: int, ux: int, uy: int, vx2: int, vy2: int, ln: int, hw: int) -> PackedInt32Array:
	var ax := x - vx2 * hw / FM.TRIG_ONE
	var ay := y - vy2 * hw / FM.TRIG_ONE
	var bx := x + vx2 * hw / FM.TRIG_ONE
	var by := y + vy2 * hw / FM.TRIG_ONE
	var dx := ux * ln / FM.TRIG_ONE
	var dy := uy * ln / FM.TRIG_ONE
	return PackedInt32Array([ax, ay, bx, by, bx + dx, by + dy, ax + dx, ay + dy])


# ------------------------------------------------------ wall helpers -----

## Edge outward normals and directions (Q12) and lengths of a polygon; the
## outward side from the polygon's turning sense, or (the original ring)
## away from (cx, cy).
static func _edges(vx: PackedInt32Array, vy: PackedInt32Array, cx: int, cy: int, by_centre: bool) -> Dictionary:
	var nv := vx.size()
	var area := 0
	for k in nv:
		area += vx[k] * vy[(k + 1) % nv] - vx[(k + 1) % nv] * vy[k]
	var en_x := PackedInt32Array()
	var en_y := PackedInt32Array()
	var ee_x := PackedInt32Array()
	var ee_y := PackedInt32Array()
	var elen := PackedInt32Array()
	for k in nv:
		var ax := vx[k]
		var ay := vy[k]
		var bx := vx[(k + 1) % nv]
		var by := vy[(k + 1) % nv]
		var l := maxi(FM.isqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay)), 1)
		var ex := (bx - ax) * FM.TRIG_ONE / l
		var ey := (by - ay) * FM.TRIG_ONE / l
		var nx := -ey
		var ny := ex
		if by_centre:
			if nx * ((ax + bx) / 2 - cx) + ny * ((ay + by) / 2 - cy) < 0:
				nx = -nx
				ny = -ny
		elif area > 0:
			nx = ey
			ny = -ex
		en_x.append(nx)
		en_y.append(ny)
		ee_x.append(ex)
		ee_y.append(ey)
		elen.append(l)
	return {"nx": en_x, "ny": en_y, "ex": ee_x, "ey": ee_y, "len": elen}


## Wall band along a polygon: wall body (outer parapet, inner face) and
## walkway by the distance from the wall line, and the ring road inside
## (kept open) within RING_W of the wall's inner side.
static func _wall_band(obs: PackedByteArray, keep: PackedByteArray, inside: PackedByteArray, ow: int, oh: int,
		vx: PackedInt32Array, vy: PackedInt32Array, t: int, pp: int, inner: int) -> void:
	var nv := vx.size()
	var margin := t / 2 + RING_W + 2
	var wd := PackedInt32Array()  # min distance (cm) to the wall line, cells near it
	wd.resize(ow * oh)
	wd.fill(1 << 30)
	var touched := PackedByteArray()
	touched.resize(ow * oh)
	touched.fill(0)
	for k in nv:
		var ax := vx[k]
		var ay := vy[k]
		var bx := vx[(k + 1) % nv]
		var by := vy[(k + 1) % nv]
		for j in range(maxi((mini(ay, by) - margin) / 2, 0), mini((maxi(ay, by) + margin) / 2 + 1, oh)):
			for i in range(maxi((mini(ax, bx) - margin) / 2, 0), mini((maxi(ax, bx) + margin) / 2 + 1, ow)):
				var d := _seg_dist_cm(i * 200 + 100, j * 200 + 100, ax * 100, ay * 100, bx * 100, by * 100)
				var c := j * ow + i
				touched[c] = 1
				if d < wd[c]:
					wd[c] = d
	var half := t * 50
	for c in ow * oh:
		if touched[c] == 0:
			continue
		var d := wd[c]
		if d > (t / 2 + RING_W) * 100:
			continue
		if d <= half:
			if inside[c] == 0:
				obs[c] = C_WALL if d > (t / 2 - pp) * 100 else C_WALK
			else:
				obs[c] = C_WALL if d > (t / 2 - inner) * 100 else C_WALK
				keep[c] = 1  # no house on the wall
		elif inside[c] != 0:
			keep[c] = 1  # ring road


## A gate on edge e of a polygon at `along` metres: centre, outward
## direction, the points outside / inside it (paths, AI), opening half
## width hw, tower radius gtr (0: none), flags.
static func _mk_gate(vx: PackedInt32Array, vy: PackedInt32Array, ed: Dictionary, e: int, along: int, hw: int,
		gtr: int, t: int, main: int, postern: int, cit: int) -> Dictionary:
	var en_x: int = (ed["nx"] as PackedInt32Array)[e]
	var en_y: int = (ed["ny"] as PackedInt32Array)[e]
	var ee_x: int = (ed["ex"] as PackedInt32Array)[e]
	var ee_y: int = (ed["ey"] as PackedInt32Array)[e]
	var gx := vx[e] + ee_x * along / FM.TRIG_ONE
	var gy := vy[e] + ee_y * along / FM.TRIG_ONE
	return {"edge": e, "along": along, "x": gx, "y": gy, "dir": FM.atan2_a(en_y, en_x),
		"ox": gx + en_x * (t / 2 + 10) / FM.TRIG_ONE, "oy": gy + en_y * (t / 2 + 10) / FM.TRIG_ONE,
		"ix": gx - en_x * (t / 2 + 4) / FM.TRIG_ONE, "iy": gy - en_y * (t / 2 + 4) / FM.TRIG_ONE,
		"hw": hw, "tr": gtr, "main": main, "postern": postern, "cit": cit}


## A gate's towers (either side of the opening), its cells across the wall
## band, and the square kept open inside it.
static func _gate_raster(obs: PackedByteArray, keep: PackedByteArray, ow: int, oh: int, gd: Dictionary, g: int,
		ed: Dictionary, t: int, sq: int, towers: Array) -> void:
	var e: int = gd["edge"]
	var en_x: int = (ed["nx"] as PackedInt32Array)[e]
	var en_y: int = (ed["ny"] as PackedInt32Array)[e]
	var ee_x: int = (ed["ex"] as PackedInt32Array)[e]
	var ee_y: int = (ed["ey"] as PackedInt32Array)[e]
	var hw: int = gd["hw"]
	var gtr: int = gd["tr"]
	if gtr > 0:
		var dir_e := FM.atan2_a(ee_y, ee_x)
		for s in [-1, 1]:
			var tx: int = int(gd["x"]) + s * ee_x * (hw + gtr) / FM.TRIG_ONE
			var ty: int = int(gd["y"]) + s * ee_y * (hw + gtr) / FM.TRIG_ONE
			if sq != 0:
				_square(obs, ow, oh, tx, ty, gtr, dir_e, C_TOWER)
			else:
				_disc(obs, ow, oh, tx, ty, gtr, C_TOWER)
			towers.append([tx, ty, gtr, sq, dir_e])
	# Gate cells: across the whole wall band within the opening.
	var gx: int = gd["x"]
	var gy: int = gd["y"]
	var half := t * 50
	for j in range(maxi((gy - t - hw) / 2, 0), mini((gy + t + hw) / 2 + 1, oh)):
		for i in range(maxi((gx - t - hw) / 2, 0), mini((gx + t + hw) / 2 + 1, ow)):
			var rx := (i * 200 + 100) - gx * 100
			var ry := (j * 200 + 100) - gy * 100
			var al := (rx * ee_x + ry * ee_y) / FM.TRIG_ONE
			var pe := (rx * en_x + ry * en_y) / FM.TRIG_ONE
			if absi(al) <= hw * 100 and absi(pe) <= half + 60:
				obs[j * ow + i] = C_GATE + g
	# Squares kept open either side of the gate.
	_keep_disc(keep, ow, oh, int(gd["ix"]), int(gd["iy"]), 7)


## Walkway segments of a wall polygon between the towers / corners at its
## vertices (cut[k] metres kept clear at vertex k) and the gates (of the
## same wall: cit 0 outer, 1 citadel) on its edges, at least 12 m long;
## SEG_LEN ints each (see SEG_LEN), with a stair STAIR_IN in from each end.
static func _segments(vx: PackedInt32Array, vy: PackedInt32Array, ed: Dictionary, gates: Array,
		cut: PackedInt32Array, t: int, pp: int, inner: int, esea: PackedInt32Array, flags: int,
		cit: int) -> Array:
	var en_x: PackedInt32Array = ed["nx"]
	var en_y: PackedInt32Array = ed["ny"]
	var ee_x: PackedInt32Array = ed["ex"]
	var ee_y: PackedInt32Array = ed["ey"]
	var elen: PackedInt32Array = ed["len"]
	var nv := vx.size()
	var off := (inner - pp) / 2  # walkway centre, outward of the wall line
	var segs: Array = []
	for k in nv:
		var cuts: Array = [[0, cut[k]], [elen[k] - cut[(k + 1) % nv], elen[k]]]
		for gd in gates:
			if int(gd["edge"]) == k and int(gd["cit"]) == cit:
				var ga: int = gd["along"]
				var gw: int = int(gd["hw"]) + 2 * int(gd["tr"]) + 1
				cuts.append([ga - gw, ga + gw])
		cuts.sort_custom(func(a, b): return a[0] < b[0])
		var s0 := 0
		for c in cuts:
			if int(c[0]) - s0 >= 12:
				var s1: int = c[0]
				var e: Array = [vx[k] + (ee_x[k] * s0 + en_x[k] * off) / FM.TRIG_ONE,
					vy[k] + (ee_y[k] * s0 + en_y[k] * off) / FM.TRIG_ONE,
					vx[k] + (ee_x[k] * s1 + en_x[k] * off) / FM.TRIG_ONE,
					vy[k] + (ee_y[k] * s1 + en_y[k] * off) / FM.TRIG_ONE,
					FM.atan2_a(en_y[k], en_x[k])]
				for a in [s0 + STAIR_IN, s1 - STAIR_IN]:
					var wx: int = vx[k] + ee_x[k] * int(a) / FM.TRIG_ONE
					var wy: int = vy[k] + ee_y[k] * int(a) / FM.TRIG_ONE
					e.append(wx + en_x[k] * off / FM.TRIG_ONE)
					e.append(wy + en_y[k] * off / FM.TRIG_ONE)
					e.append(wx - en_x[k] * (t / 2 - inner / 2) / FM.TRIG_ONE)
					e.append(wy - en_y[k] * (t / 2 - inner / 2) / FM.TRIG_ONE)
					e.append(wx - en_x[k] * (t / 2 + RING_W / 2) / FM.TRIG_ONE)
					e.append(wy - en_y[k] * (t / 2 + RING_W / 2) / FM.TRIG_ONE)
				e.append(flags | (SEG_SEA if esea[k] != 0 else 0))
				segs.append(e)
			s0 = maxi(s0, int(c[1]))
	return segs


## Stairs: the wall's inner face (C_WALL cells inside the polygon `mask`)
## within STAIR_HW of each segment end's stair point becomes C_STAIR.
static func _stairs(obs: PackedByteArray, mask: PackedByteArray, ow: int, oh: int, segs: Array, _t: int,
		inner: int) -> void:
	for sg in segs:
		var a: Array = sg
		var dx := int(a[2]) - int(a[0])
		var dy := int(a[3]) - int(a[1])
		var l := maxi(FM.isqrt(dx * dx + dy * dy), 1)
		var ex := dx * FM.TRIG_ONE / l
		var ey := dy * FM.TRIG_ONE / l
		var nx := FM.cos_a(int(a[4]))
		var ny := FM.sin_a(int(a[4]))
		var reach := (inner / 2 + 1) * 100
		for end in 2:
			var sx: int = a[7 + end * 6]
			var sy: int = a[8 + end * 6]
			var r := STAIR_HW + inner / 2 + 2
			for j in range(maxi((sy - r) / 2, 0), mini((sy + r) / 2 + 1, oh)):
				for i in range(maxi((sx - r) / 2, 0), mini((sx + r) / 2 + 1, ow)):
					var c := j * ow + i
					if obs[c] != C_WALL or mask[c] == 0:
						continue
					var rx := i * 200 + 100 - sx * 100
					var ry := j * 200 + 100 - sy * 100
					var al := (rx * ex + ry * ey) / FM.TRIG_ONE
					var pe := (rx * nx + ry * ny) / FM.TRIG_ONE
					if absi(al) <= STAIR_HW * 100 and absi(pe) <= reach:
						obs[c] = C_STAIR


## Ditch outside the land walls: open cells between d0 and d1 metres from
## the wall line, except the causeways in front of the outer gates.
static func _ditch(obs: PackedByteArray, inside: PackedByteArray, ow: int, oh: int, vx: PackedInt32Array,
		vy: PackedInt32Array, esea: PackedInt32Array, gates: Array, n_outer: int, d0: int, d1: int) -> void:
	var nv := vx.size()
	var margin := d1 + 2
	var wd := PackedInt32Array()
	wd.resize(ow * oh)
	wd.fill(1 << 30)
	for k in nv:
		var ax := vx[k]
		var ay := vy[k]
		var bx := vx[(k + 1) % nv]
		var by := vy[(k + 1) % nv]
		for j in range(maxi((mini(ay, by) - margin) / 2, 0), mini((maxi(ay, by) + margin) / 2 + 1, oh)):
			for i in range(maxi((mini(ax, bx) - margin) / 2, 0), mini((maxi(ax, bx) + margin) / 2 + 1, ow)):
				var c := j * ow + i
				if inside[c] != 0:
					continue
				var d := _seg_dist_cm(i * 200 + 100, j * 200 + 100, ax * 100, ay * 100, bx * 100, by * 100)
				if esea[k] != 0:
					d = -1  # by the sea wall: no ditch
				if d < wd[c]:
					wd[c] = d
	for c in ow * oh:
		var d := wd[c]
		if d < d0 * 100 or d > d1 * 100 or obs[c] != C_OPEN:
			continue
		var i := c % ow
		var j := c / ow
		var on_way := false
		for g in n_outer:
			var gd: Dictionary = gates[g]
			var gdir: int = gd["dir"]
			var rx := i * 2 + 1 - int(gd["x"])
			var ry := j * 2 + 1 - int(gd["y"])
			var al := (ry * FM.cos_a(gdir) - rx * FM.sin_a(gdir)) / FM.TRIG_ONE
			var outw := (rx * FM.cos_a(gdir) + ry * FM.sin_a(gdir)) / FM.TRIG_ONE
			if absi(al) <= int(gd["hw"]) + CAUSEWAY_HW and outw > 0:
				on_way = true
				break
		if not on_way:
			obs[c] = C_DITCH


## Distance (cm) from point (px, py) to segment a-b (all cm).
static func _seg_dist_cm(px: int, py: int, ax: int, ay: int, bx: int, by: int) -> int:
	var dx := bx - ax
	var dy := by - ay
	var rx := px - ax
	var ry := py - ay
	var den := dx * dx + dy * dy
	var num := rx * dx + ry * dy
	if den <= 0 or num <= 0:
		return FM.isqrt(rx * rx + ry * ry)
	if num >= den:
		var qx := px - bx
		var qy := py - by
		return FM.isqrt(qx * qx + qy * qy)
	var cr := absi(rx * dy - ry * dx)
	return cr / maxi(FM.isqrt(den), 1)


## Point (x, y) (m) inside the polygon (crossing count).
static func _pt_in(vx: PackedInt32Array, vy: PackedInt32Array, x: int, y: int) -> bool:
	var n := vx.size()
	var c := false
	for k in n:
		var k2 := (k + 1) % n
		if (vy[k] > y) != (vy[k2] > y):
			var xi := vx[k] + (vx[k2] - vx[k]) * (y - vy[k]) / (vy[k2] - vy[k])
			if x < xi:
				c = not c
	return c


## Distance (m) from (x, y) to the polygon's outline.
static func _poly_dist(vx: PackedInt32Array, vy: PackedInt32Array, x: int, y: int) -> int:
	var n := vx.size()
	var best := 1 << 30
	for k in n:
		var k2 := (k + 1) % n
		best = mini(best, _seg_dist_cm(x * 100, y * 100, vx[k] * 100, vy[k] * 100, vx[k2] * 100, vy[k2] * 100))
	return best / 100


## Scanline fill: cells whose centre is inside the polygon get 1.
static func _fill_poly(mask: PackedByteArray, ow: int, oh: int, vx: PackedInt32Array, vy: PackedInt32Array) -> void:
	var nv := vx.size()
	for j in oh:
		var yc := j * 200 + 100  # cm
		var xs: Array[int] = []
		for k in nv:
			var ay := vy[k] * 100
			var by := vy[(k + 1) % nv] * 100
			if ay == by:
				continue
			if (yc >= ay and yc < by) or (yc >= by and yc < ay):
				var ax := vx[k] * 100
				var bx := vx[(k + 1) % nv] * 100
				xs.append(ax + (yc - ay) * (bx - ax) / (by - ay))
		if xs.size() < 2:
			continue
		xs.sort()
		var q := 0
		while q + 1 < xs.size():
			var i0 := maxi((xs[q] - 100 + 199) / 200, 0)
			var i1 := mini((xs[q + 1] - 100) / 200, ow - 1)
			for i in range(i0, i1 + 1):
				mask[j * ow + i] = 1
			q += 2


## Cells (indices) whose centre lies inside a small polygon (scanline over
## its bounding box).
static func _poly_cells(xs: PackedInt32Array, ys: PackedInt32Array, ow: int, oh: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var nv := xs.size()
	var y0 := ys[0]
	var y1 := ys[0]
	for k in nv:
		y0 = mini(y0, ys[k])
		y1 = maxi(y1, ys[k])
	for j in range(maxi(y0 / 2 - 1, 0), mini(y1 / 2 + 2, oh)):
		var yc := j * 200 + 100
		var cr: Array[int] = []
		for k in nv:
			var ay := ys[k] * 100
			var by := ys[(k + 1) % nv] * 100
			if ay == by:
				continue
			if (yc >= ay and yc < by) or (yc >= by and yc < ay):
				var ax := xs[k] * 100
				var bx := xs[(k + 1) % nv] * 100
				cr.append(ax + (yc - ay) * (bx - ax) / (by - ay))
		if cr.size() < 2:
			continue
		cr.sort()
		var q := 0
		while q + 1 < cr.size():
			var i0 := maxi((cr[q] - 100 + 199) / 200, 0)
			var i1 := mini((cr[q + 1] - 100) / 200, ow - 1)
			for i in range(i0, i1 + 1):
				out.append(j * ow + i)
			q += 2
	return out


static func _cells_free(cells: PackedInt32Array, inside: PackedByteArray, keep: PackedByteArray,
		occ: PackedByteArray) -> bool:
	for c in cells:
		if inside[c] == 0 or keep[c] != 0 or occ[c] != 0:
			return false
	return true


static func _disc(g: PackedByteArray, ow: int, oh: int, x: int, y: int, r: int, v: int) -> void:
	var r2 := r * r * 10000
	for j in range(maxi((y - r) / 2, 0), mini((y + r) / 2 + 1, oh)):
		for i in range(maxi((x - r) / 2, 0), mini((x + r) / 2 + 1, ow)):
			var dx := i * 200 + 100 - x * 100
			var dy := j * 200 + 100 - y * 100
			if dx * dx + dy * dy <= r2:
				g[j * ow + i] = v


## Square of half side r turned to dir.
static func _square(g: PackedByteArray, ow: int, oh: int, x: int, y: int, r: int, dir: int, v: int) -> void:
	var c := FM.cos_a(dir)
	var s := FM.sin_a(dir)
	var rr := r * 142 / 100 + 1
	for j in range(maxi((y - rr) / 2, 0), mini((y + rr) / 2 + 1, oh)):
		for i in range(maxi((x - rr) / 2, 0), mini((x + rr) / 2 + 1, ow)):
			var dx := i * 200 + 100 - x * 100
			var dy := j * 200 + 100 - y * 100
			if absi((dx * c + dy * s) / FM.TRIG_ONE) <= r * 100 and absi((dy * c - dx * s) / FM.TRIG_ONE) <= r * 100:
				g[j * ow + i] = v


## An interval tower: only the part outside the walkway and the town (the
## walkway runs past it).
static func _bastion(obs: PackedByteArray, inside: PackedByteArray, ow: int, oh: int, x: int, y: int, r: int,
		dir: int, sq: int) -> void:
	var c := FM.cos_a(dir)
	var s := FM.sin_a(dir)
	var rr := r * 142 / 100 + 1
	for j in range(maxi((y - rr) / 2, 0), mini((y + rr) / 2 + 1, oh)):
		for i in range(maxi((x - rr) / 2, 0), mini((x + rr) / 2 + 1, ow)):
			var k := j * ow + i
			if inside[k] != 0 or (obs[k] != C_OPEN and obs[k] != C_WALL):
				continue
			var dx := i * 200 + 100 - x * 100
			var dy := j * 200 + 100 - y * 100
			var hit := false
			if sq != 0:
				hit = absi((dx * c + dy * s) / FM.TRIG_ONE) <= r * 100 and absi((dy * c - dx * s) / FM.TRIG_ONE) <= r * 100
			else:
				hit = dx * dx + dy * dy <= r * r * 10000
			if hit:
				obs[k] = C_TOWER


static func _keep_disc(g: PackedByteArray, ow: int, oh: int, x: int, y: int, r: int) -> void:
	_disc(g, ow, oh, x, y, r, 1)


static func _keep_rect(g: PackedByteArray, ow: int, oh: int, x0: int, y0: int, x1: int, y1: int) -> void:
	_set_rect(g, ow, oh, x0, y0, x1, y1, 1)


## Cells whose centre lies in [x0, x1) x [y0, y1) (metres) get v.
static func _set_rect(g: PackedByteArray, ow: int, oh: int, x0: int, y0: int, x1: int, y1: int, v: int) -> void:
	for j in range(maxi(y0 / 2, 0), mini((y1 + 1) / 2, oh)):
		for i in range(maxi(x0 / 2, 0), mini((x1 + 1) / 2, ow)):
			var xc := i * 2 + 1
			var yc := j * 2 + 1
			if xc >= x0 and xc < x1 and yc >= y0 and yc < y1:
				g[j * ow + i] = v


static func _mark_rect(g: PackedByteArray, ow: int, oh: int, x0: int, y0: int, x1: int, y1: int) -> void:
	_set_rect(g, ow, oh, x0, y0, x1, y1, 1)


## Every cell of the rectangle is inside the footprint, not kept open and
## not already built on.
static func _rect_free(inside: PackedByteArray, keep: PackedByteArray, occ: PackedByteArray, ow: int,
		oh: int, x0: int, y0: int, x1: int, y1: int) -> bool:
	if x0 < 0 or y0 < 0 or x1 > ow * 2 or y1 > oh * 2:
		return false
	for j in range(y0 / 2, (y1 + 1) / 2):
		for i in range(x0 / 2, (x1 + 1) / 2):
			var c := j * ow + i
			if inside[c] == 0 or keep[c] != 0 or occ[c] != 0:
				return false
	return true


## Cells within hw metres of segment a-b get 1.
static func _keep_seg(g: PackedByteArray, ow: int, oh: int, ax: int, ay: int, bx: int, by: int, hw: int) -> void:
	for j in range(maxi((mini(ay, by) - hw) / 2, 0), mini((maxi(ay, by) + hw) / 2 + 1, oh)):
		for i in range(maxi((mini(ax, bx) - hw) / 2, 0), mini((maxi(ax, bx) + hw) / 2 + 1, ow)):
			if _seg_dist_cm(i * 200 + 100, j * 200 + 100, ax * 100, ay * 100, bx * 100, by * 100) <= hw * 100:
				g[j * ow + i] = 1


static func _veg_seg(veg: PackedByteArray, vw: int, vh: int, ax: int, ay: int, bx: int, by: int, hw: int,
		bit: int) -> void:
	for j in range(maxi((mini(ay, by) - hw) / 4, 0), mini((maxi(ay, by) + hw) / 4 + 1, vh)):
		for i in range(maxi((mini(ax, bx) - hw) / 4, 0), mini((maxi(ax, bx) + hw) / 4 + 1, vw)):
			if _seg_dist_cm(i * 400 + 200, j * 400 + 200, ax * 100, ay * 100, bx * 100, by * 100) <= hw * 100 + 100:
				veg[j * vw + i] |= bit


# ------------------------------------------------------------ nav graph ----

## Waypoint graph for unit paths: gates (outside, gate, inside), a ring of
## points outside the walls, the ring road inside, the plaza, points along
## the main streets and the street grid's crossings, and `extra` points
## (x, y pairs: other grids' crossings, lane bends, the citadel, beyond a
## ditch). Edges join nodes up to EDGE_MAX apart with a clear line 3 m wide
## (a gate's cells only for edges to that gate's own node, so a closed gate
## cuts exactly its node). Returns {"x", "y", "gate", "e0", "to", "w"}
## (metres, CSR adjacency).
static func _nav_graph(obs: PackedByteArray, ow: int, oh: int, w_m: int, h_m: int,
		vx: PackedInt32Array, vy: PackedInt32Array, en_x: PackedInt32Array, en_y: PackedInt32Array,
		ee_x: PackedInt32Array, ee_y: PackedInt32Array, elen: PackedInt32Array, gates: Array,
		cx: int, cy: int, r0: int, t: int, tow_r: int, px: int, py: int, hs: int, streets: Array,
		sxs: PackedInt32Array, sys: PackedInt32Array, inside: PackedByteArray, walls: int,
		extra: PackedInt32Array) -> Dictionary:
	var nx := PackedInt32Array()
	var ny := PackedInt32Array()
	var ng := PackedInt32Array()
	# (Returns the node's index, an existing one within 4 m, or -1.)
	var add := func(x: int, y: int, g: int) -> int:
		if x < 4 or y < 4 or x > w_m - 4 or y > h_m - 4:
			return -1
		var c := mini(y / 2, oh - 1) * ow + mini(x / 2, ow - 1)
		var k := obs[c]
		if g < 0 and k != C_OPEN:
			return -1
		for q in nx.size():
			if absi(nx[q] - x) < 4 and absi(ny[q] - y) < 4:
				return q
		nx.append(x)
		ny.append(y)
		ng.append(g)
		return nx.size() - 1
	var gate_links: Array = []  # [gate node, outside node, inside node]
	for g in gates.size():
		var gd: Dictionary = gates[g]
		var n_o: int = add.call(int(gd["ox"]), int(gd["oy"]), -1)
		var n_g: int = add.call(int(gd["x"]), int(gd["y"]), g)
		var n_i: int = add.call(int(gd["ix"]), int(gd["iy"]), -1)
		gate_links.append([n_g, n_o, n_i])
	var nv := vx.size()
	if walls > 0:
		for k in nv:
			# Outside: round the tower at the vertex and along the edge (ends
			# included, clear of the towers); inside: the ring road.
			var rx := vx[k] - cx
			var ry := vy[k] - cy
			var rl := maxi(FM.isqrt(rx * rx + ry * ry), 1)
			var out_d := t / 2 + tow_r + 7
			add.call(vx[k] + rx * out_d / rl, vy[k] + ry * out_d / rl, -1)
			var in_d := t / 2 + RING_W / 2 + 3
			add.call(vx[k] - rx * in_d / rl, vy[k] - ry * in_d / rl, -1)
			var steps := maxi((elen[k] + 19) / 20, 1)
			for s in range(0, steps + 1):
				var al := elen[k] * s / steps
				var bx := vx[k] + ee_x[k] * al / FM.TRIG_ONE
				var by := vy[k] + ee_y[k] * al / FM.TRIG_ONE
				add.call(bx + en_x[k] * (t / 2 + tow_r + 5) / FM.TRIG_ONE, by + en_y[k] * (t / 2 + tow_r + 5) / FM.TRIG_ONE, -1)
				if s > 0 and s < steps:
					add.call(bx - en_x[k] * (t / 2 + RING_W / 2) / FM.TRIG_ONE,
						by - en_y[k] * (t / 2 + RING_W / 2) / FM.TRIG_ONE, -1)
	else:
		var rr := r0 * 128 / 100
		var n_out := maxi(rr * 6 / NODE_STEP, 8)
		for s in n_out:
			var a := s * 1024 / n_out
			add.call(cx + FM.cos_a(a) * rr / FM.TRIG_ONE, cy + FM.sin_a(a) * rr / FM.TRIG_ONE, -1)
	add.call(px, py, -1)
	for c in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		add.call(px + c.x * (hs - 3), py + c.y * (hs - 3), -1)
	for s in streets:
		var a: Array = s
		var l := FM.isqrt((int(a[2]) - int(a[0])) * (int(a[2]) - int(a[0])) + (int(a[3]) - int(a[1])) * (int(a[3]) - int(a[1])))
		var steps := maxi(l / 25, 1)
		for q in range(0, steps + 1):
			add.call(int(a[0]) + (int(a[2]) - int(a[0])) * q / steps, int(a[1]) + (int(a[3]) - int(a[1])) * q / steps, -1)
	for sy in sys:
		for sx in sxs:
			var c := mini(sy / 2, oh - 1) * ow + mini(sx / 2, ow - 1)
			if sx < 0 or sy < 0 or sx >= w_m or sy >= h_m:
				continue
			# Street crossings inside the settlement (and just outside it).
			var near_in := inside[c] != 0
			if not near_in:
				var dx := sx - cx
				var dy := sy - cy
				near_in = walls == 0 and dx * dx + dy * dy < r0 * r0 * 3 / 2
			if near_in:
				add.call(sx, sy, -1)
	for q in extra.size() / 2:
		add.call(extra[q * 2], extra[q * 2 + 1], -1)
	# Edges.
	var n := nx.size()
	var adj: Array = []
	for a in n:
		adj.append([])
	for a in n:
		for b in range(a + 1, n):
			var dx := nx[b] - nx[a]
			var dy := ny[b] - ny[a]
			if absi(dx) > EDGE_MAX or absi(dy) > EDGE_MAX:
				continue
			var l2 := dx * dx + dy * dy
			if l2 > EDGE_MAX * EDGE_MAX:
				continue
			var allow := ng[a] if ng[a] >= 0 else ng[b]
			if not _clear_fat(obs, ow, oh, nx[a], ny[a], nx[b], ny[b], allow):
				continue
			var w := FM.isqrt(l2 * 64)  # eighths of a metre
			(adj[a] as Array).append([b, w])
			(adj[b] as Array).append([a, w])
	# A gate always joins its own outside and inside points (the 3 m line
	# can clip a wall corner beside a short gate edge, as at a citadel).
	for gl in gate_links:
		var n_g: int = gl[0]
		if n_g < 0 or ng[n_g] < 0:
			continue
		for side in [1, 2]:
			var n_s: int = gl[side]
			if n_s < 0 or n_s == n_g:
				continue
			var linked := false
			for e in adj[n_g]:
				if int(e[0]) == n_s:
					linked = true
			if not linked:
				var dx2 := nx[n_s] - nx[n_g]
				var dy2 := ny[n_s] - ny[n_g]
				var w2 := FM.isqrt((dx2 * dx2 + dy2 * dy2) * 64)
				(adj[n_g] as Array).append([n_s, w2])
				(adj[n_s] as Array).append([n_g, w2])
	_join_components(obs, ow, oh, nx, ny, ng, adj)
	var e0 := PackedInt32Array()
	var to := PackedInt32Array()
	var ww := PackedInt32Array()
	for a in n:
		e0.append(to.size())
		for e in adj[a]:
			to.append(int(e[0]))
			ww.append(int(e[1]))
	e0.append(to.size())
	return {"x": nx, "y": ny, "gate": ng, "e0": e0, "to": to, "w": ww}


## Join graph pieces: while the graph falls apart, link the piece of node
## 0 to another piece by the shortest clear line between them (of the 24
## shortest candidate pairs), whatever its length.
static func _join_components(obs: PackedByteArray, ow: int, oh: int, nx: PackedInt32Array,
		ny: PackedInt32Array, ng: PackedInt32Array, adj: Array) -> void:
	var n := nx.size()
	for it in 24:
		var comp := PackedInt32Array()
		comp.resize(n)
		comp.fill(-1)
		var stack: Array[int] = [0]
		comp[0] = 0
		var reached := 1
		while not stack.is_empty():
			var v: int = stack.pop_back()
			for e in adj[v]:
				var b: int = e[0]
				if comp[b] < 0:
					comp[b] = 0
					reached += 1
					stack.append(b)
		if reached >= n:
			return
		# Candidate pairs (in, out) by distance (then a, then b), the 24
		# shortest tried in that order. (They are picked one at a time from
		# the list rather than by sorting it all: the same order, far
		# cheaper, as the first or second usually joins.)
		var pd := PackedInt64Array()
		var pa := PackedInt32Array()
		var pb := PackedInt32Array()
		for a in n:
			if comp[a] != 0:
				continue
			for b in n:
				if comp[b] == 0:
					continue
				var dx := nx[b] - nx[a]
				var dy := ny[b] - ny[a]
				pd.append(dx * dx + dy * dy)
				pa.append(a)
				pb.append(b)
		var joined := false
		var np := pd.size()
		var used := PackedByteArray()
		used.resize(np)
		for k in mini(np, 24):
			var bi := -1
			for q in np:
				if used[q] != 0:
					continue
				if bi < 0 or pd[q] < pd[bi] or (pd[q] == pd[bi] and (pa[q] < pa[bi] or (pa[q] == pa[bi] and pb[q] < pb[bi]))):
					bi = q
			used[bi] = 1
			var a: int = pa[bi]
			var b: int = pb[bi]
			var allow := ng[a] if ng[a] >= 0 else ng[b]
			if _clear_fat(obs, ow, oh, nx[a], ny[a], nx[b], ny[b], allow):
				var w := FM.isqrt(int(pd[bi]) * 64)
				(adj[a] as Array).append([b, w])
				(adj[b] as Array).append([a, w])
				joined = true
				break
		if not joined:
			return


## A clear line 3 m wide between two points (metres): the centre line and
## lines 1.5 m either side, sampled every metre. Gate cells are blocked
## except those of gate `allow`.
static func _clear_fat(obs: PackedByteArray, ow: int, oh: int, ax: int, ay: int, bx: int, by: int,
		allow: int) -> bool:
	var dx := bx - ax
	var dy := by - ay
	var l := maxi(FM.isqrt(dx * dx + dy * dy), 1)
	var ox := -dy * 150 / l  # 1.5 m across, in cm
	var oy := dx * 150 / l
	for q in l + 1:
		var x := ax * 100 + dx * 100 * q / l
		var y := ay * 100 + dy * 100 * q / l
		for s in 3:
			var sx := x + ox * (s - 1)
			var sy := y + oy * (s - 1)
			if sx < 0 or sy < 0:
				return false
			var i := sx / 200
			var j := sy / 200
			if i >= ow or j >= oh:
				return false
			var k := obs[j * ow + i]
			if k != C_OPEN and k != C_GATE + allow:
				return false
	return true


# ------------------------------------------------------------- river ------

## A crossing's geometry from its scenario key {id, kind (0 ford / 1
## bridge), seed, bank (the sim side holding the far bank)} on a field
## w_m x h_m: every number drawn from the seed alone (so the ford and the
## bridge of one seed share their river), the crossing's x range [xa, xb)
## (even metres) about the field's centre line.
static func river_geom(rv: Dictionary, w_m: int, h_m: int) -> Dictionary:
	var sd := int(rv.get("seed", int(rv.get("id", 0)) * 7 + 1)) & 0x7FFFFFFF
	var rng := _rng(sd * 7919 + 4111)
	var hw := _rr(rng, RIV_HW[0], RIV_HW[1])
	var a1 := _rr(rng, RIV_A1[0], RIV_A1[1])
	var l1 := _rr(rng, RIV_L1[0], RIV_L1[1])
	var ph := _rr(rng, -60, 60)
	var a2 := _rr(rng, RIV_A2[0], RIV_A2[1])
	var l2 := _rr(rng, RIV_L2[0], RIV_L2[1])
	var p2 := _r(rng, 1024)
	var off := _rr(rng, -RIV_OFF, RIV_OFF)
	var fw := _rr(rng, FORD_W[0] / 2, FORD_W[1] / 2) * 2
	var rises: Array = []
	for s in 2:
		# [x offset from the crossing, back from the water, radius, height]:
		# s 0 the far bank (canonical top), 1 the near bank.
		rises.append([_rr(rng, -70, 70), _rr(rng, RISE_BACK[0], RISE_BACK[1]), _rr(rng, RISE_R[0], RISE_R[1]),
			_rr(rng, RISE_H[0], RISE_H[1])])
	var kind := clampi(int(rv.get("kind", 0)), 0, 1)
	var cw := BRIDGE_W if kind == 1 else fw
	var xc := w_m / 2 + off
	var xa := (xc - cw / 2) & ~1
	return {"seed": sd, "id": int(rv.get("id", 0)), "kind": kind, "hw": hw, "a1": a1, "l1": l1, "ph": ph,
		"a2": a2, "l2": l2, "p2": p2, "xc": xc, "xa": xa, "xb": xa + cw, "fw": fw, "rises": rises,
		"bank": clampi(int(rv.get("bank", 1)), 0, 1), "flip": 1 if int(rv.get("bank", 1)) == 0 else 0,
		"w": w_m, "h": h_m}


## Canonical centre line's y (cm) at x (m): the main bend's apex (toward
## the far bank, the top) at the crossing, plus a small wiggle.
static func river_y(g: Dictionary, x: int) -> int:
	var d := x - int(g["xc"])
	var a := (d * 1024 / int(g["l1"]) + int(g["ph"])) & 1023
	var b := (d * 1024 / int(g["l2"]) + int(g["p2"])) & 1023
	return int(g["h"]) * 50 - int(g["a1"]) * 100 * FM.cos_a(a) / FM.TRIG_ONE \
		+ int(g["a2"]) * 100 * FM.sin_a(b) / FM.TRIG_ONE


## Final frame (as the battle sees it): the river's centre y (cm) at x (m).
static func river_cy(g: Dictionary, x: int) -> int:
	if int(g["flip"]) != 0:
		return int(g["h"]) * 100 - river_y(g, int(g["w"]) - x)
	return river_y(g, x)


## Final frame: y (cm) of the water's edge facing side `side` (0: the
## bottom bank, 1: the top) at x (m).
static func river_edge(g: Dictionary, x: int, side: int) -> int:
	var c := river_cy(g, x)
	return c + int(g["hw"]) * 100 if side == 0 else c - int(g["hw"]) * 100


## Final frame: the water's edge facing `side` nearest that side's edge of
## the field over [x0, x1] (m; sampled every 2 m), in metres rounded away
## from the water.
static func river_reach(g: Dictionary, x0: int, x1: int, side: int) -> int:
	var best := -(1 << 30) if side == 0 else (1 << 30)
	var x := x0
	while true:
		var e := river_edge(g, clampi(x, 0, int(g["w"])), side)
		best = maxi(best, e) if side == 0 else mini(best, e)
		if x >= x1:
			break
		x = mini(x + 2, x1)
	return (best + 99) / 100 if side == 0 else best / 100


## Final frame: the crossing's mouth on side `side`'s bank (m): the middle
## of the crossing, RIV_MOUTH beyond the water.
static func river_mouth(g: Dictionary, side: int) -> Vector2i:
	var xm := (int(g["xa"]) + int(g["xb"])) / 2
	if int(g["flip"]) != 0:
		xm = int(g["w"]) - xm
	var xa := xm - (int(g["xb"]) - int(g["xa"])) / 2
	var xb := xm + (int(g["xb"]) - int(g["xa"])) / 2
	var y := river_reach(g, xa, xb, side)
	return Vector2i(xm, y + RIV_MOUTH if side == 0 else y - RIV_MOUTH)


## Height features of a crossing (terrain.gd F_BUMP rows, canonical frame):
## a low rise on each bank.
static func river_rises(g: Dictionary) -> Array:
	var out: Array = []
	var xc := int(g["xc"])
	for s in 2:
		var r: Array = g["rises"][s]
		var x := xc + int(r[0])
		var e := river_y(g, x) / 100 + (-int(g["hw"]) if s == 0 else int(g["hw"]))
		var y := e - int(r[1]) if s == 0 else e + int(r[1])
		out.append([1, x, y, int(r[2]), int(r[3])])
	return out


## Carve the river's bed into the canonical height grid (nodes 4 m apart):
## RIV_DEPTH below where it lies, rising to the plain over RIV_BANK.
static func river_carve(h: PackedInt32Array, nx: int, ny: int, g: Dictionary) -> void:
	var hw := int(g["hw"]) * 100
	var band := RIV_BANK * 100
	for i in nx:
		var yc := river_y(g, i * 4)
		for j in ny:
			var d := absi(j * 400 - yc) - hw
			if d >= band:
				continue
			var t := 0
			if d > 0:
				# smoothstep(d / band) in 1/1024
				var u := d * 1024 / band
				t = u * u * (3072 - 2 * u) / (1024 * 1024)
			h[j * nx + i] -= RIV_DEPTH * M * (1024 - t) / 1024


## The river on a field map: rasterise water, ford and bridge (canonical
## frame) into obs (C_WATER where nobody goes; ford and bridge open ground)
## and the rv grid; the sea bit on the water's 4 m cells (the view's water)
## and no trees near it; then turn everything round if side 0 holds the far
## bank, and build the way across (nav graph, final frame) and the layout.
static func _river(out: Dictionary, g: Dictionary, veg: PackedByteArray, vw: int, vh: int, hgt: Dictionary,
		w_m: int, h_m: int, rc: Array = [], lcells: PackedByteArray = PackedByteArray(),
		lnodes: PackedInt32Array = PackedInt32Array()) -> void:
	var ow := w_m / 2
	var oh := h_m / 2
	if rc.is_empty():
		rc = _river_cells(g, w_m, h_m)
	var obs: PackedByteArray = rc[0]
	var rvg: PackedByteArray = rc[1]
	var hw := int(g["hw"]) * 100
	var xa := int(g["xa"])
	var xb := int(g["xb"])
	# Landforms on its banks (canonical frame, clear of the water).
	if lcells.size() == ow * oh:
		for c in lcells.size():
			if lcells[c] != 0 and obs[c] == C_OPEN:
				obs[c] = lcells[c]
	# The view's water (4 m cells whose centre is water or under the bridge)
	# and no trees on or near it.
	var clear := hw + RIV_CLEAR * 100
	for i in vw:
		var x := i * 4 + 2
		var yc := river_y(g, mini(x, w_m))
		for j in range(maxi((yc - clear) / 400 - 1, 0), mini((yc + clear) / 400 + 2, vh)):
			var d := absi((j * 4 + 2) * 100 - yc)
			if d >= clear:
				continue
			var k := j * vw + i
			veg[k] &= ~V_DENS
			var oc := mini(j * 2 + 1, oh - 1) * ow + mini(i * 2 + 1, ow - 1)
			if rvg[oc] == R_WATER or rvg[oc] == R_BRIDGE:
				veg[k] |= V_WATER
	# The crossing's approaches stay clear of trees (40 m either side).
	var ycx := river_y(g, (xa + xb) / 2) / 100
	_veg_rect(veg, vw, vh, xa - 12, ycx - int(g["hw"]) - 40, xb + 12, ycx + int(g["hw"]) + 40, 0)
	out["obs"] = obs
	out["ow"] = ow
	out["oh"] = oh
	out["obs_on"] = 1
	out["rv"] = rvg
	out["riv_on"] = 1
	if int(g["flip"]) != 0:
		for key in ["veg", "obs", "rv"]:
			var gr: PackedByteArray = out[key]
			var gn := gr.size()
			for k in gn / 2:
				var a := gr[k]
				gr[k] = gr[gn - 1 - k]
				gr[gn - 1 - k] = a
		if hgt.has("h"):
			var hh: PackedInt32Array = hgt["h"]
			var n2 := hh.size()
			for k in n2 / 2:
				var a2 := hh[k]
				hh[k] = hh[n2 - 1 - k]
				hh[n2 - 1 - k] = a2
	# The way across (final frame): a row of nodes along each bank, the
	# crossing's two mouths and its middle (and the nodes round the
	# landforms, last).
	var nxs := PackedInt32Array()
	var nys := PackedInt32Array()
	var add := func(x: int, y: int) -> void:
		if x < 4 or y < 4 or x > w_m - 4 or y > h_m - 4:
			return
		if obs[mini(y / 2, oh - 1) * ow + mini(x / 2, ow - 1)] != C_OPEN:
			return
		for q in nxs.size():
			if absi(nxs[q] - x) < 4 and absi(nys[q] - y) < 4:
				return
		nxs.append(x)
		nys.append(y)
	var m0 := river_mouth(g, 0)
	var m1 := river_mouth(g, 1)
	add.call(m0.x, m0.y)
	add.call(m1.x, m1.y)
	add.call(m0.x, river_cy(g, m0.x) / 100)
	for s in 2:
		var k := -(m0.x / RIV_STEP)
		while m0.x + k * RIV_STEP < w_m:
			var x := m0.x + k * RIV_STEP
			k += 1
			if x < 8 or x > w_m - 8:
				continue
			var e := river_reach(g, maxi(x - 16, 0), mini(x + 16, w_m), s)
			add.call(x, e + RIV_ROW if s == 0 else e - RIV_ROW)
	var fl := int(g["flip"]) != 0
	for q in lnodes.size() / 2:
		add.call(w_m - lnodes[q * 2] if fl else lnodes[q * 2], h_m - lnodes[q * 2 + 1] if fl else lnodes[q * 2 + 1])
	var ng := PackedInt32Array()
	ng.resize(nxs.size())
	ng.fill(-1)
	var nav := _graph(obs, ow, oh, nxs, nys, ng)
	var xm := m0.x
	var half := (xb - xa) / 2
	out["river"] = {"kind": int(g["kind"]), "id": int(g["id"]), "seed": int(g["seed"]), "hw": int(g["hw"]),
		"bank": int(g["bank"]), "x0": xm - half, "x1": xm + half, "mouth": [[m0.x, m0.y], [m1.x, m1.y]],
		"geom": g, "nav": nav}


## A crossing's cells (canonical frame): [obs (C_WATER where nobody goes;
## ford and bridge open ground), rv (R_*)].
static func _river_cells(g: Dictionary, w_m: int, h_m: int) -> Array:
	var ow := w_m / 2
	var oh := h_m / 2
	var obs := PackedByteArray()
	obs.resize(ow * oh)
	obs.fill(C_OPEN)
	var rvg := PackedByteArray()
	rvg.resize(ow * oh)
	rvg.fill(R_LAND)
	var hw := int(g["hw"]) * 100
	var xa := int(g["xa"])
	var xb := int(g["xb"])
	var cross := R_BRIDGE if int(g["kind"]) == 1 else R_FORD
	for i in ow:
		var x := i * 2 + 1
		var yc := river_y(g, x)
		var in_x := x >= xa and x < xb
		for j in range(maxi((yc - hw) / 200 - 1, 0), mini((yc + hw) / 200 + 2, oh)):
			if absi((j * 2 + 1) * 100 - yc) >= hw:
				continue
			var c := j * ow + i
			if in_x:
				rvg[c] = cross
			else:
				rvg[c] = R_WATER
				obs[c] = C_WATER
	return [obs, rvg]


# --------------------------------------------------------------- flip -----

## Turn the whole map 180 degrees (x -> w - x, y -> h - y): grids reversed,
## coordinates mirrored, directions turned by half a turn.
static func _flip_all(out: Dictionary, hgt: Dictionary, w_m: int, h_m: int) -> void:
	for key in ["veg", "obs"]:
		var g: PackedByteArray = out[key]
		var n := g.size()
		for k in n / 2:
			var a := g[k]
			g[k] = g[n - 1 - k]
			g[n - 1 - k] = a
	if hgt.has("h"):
		var h: PackedInt32Array = hgt["h"]
		var n2 := h.size()
		for k in n2 / 2:
			var a2 := h[k]
			h[k] = h[n2 - 1 - k]
			h[n2 - 1 - k] = a2
	if out.has("land"):
		_flip_land(out["land"], w_m, h_m)
	var lay: Dictionary = out["city"]
	var fx := func(x: int) -> int: return w_m - x
	var fy := func(y: int) -> int: return h_m - y
	var fpts := func(arr, start: int, count: int) -> void:
		for q in count:
			arr[start + q * 2] = w_m - int(arr[start + q * 2])
			arr[start + q * 2 + 1] = h_m - int(arr[start + q * 2 + 1])
	lay["cx"] = fx.call(int(lay["cx"]))
	lay["cy"] = fy.call(int(lay["cy"]))
	var poly: PackedInt32Array = lay["poly"]
	fpts.call(poly, 0, poly.size() / 2)
	lay["poly"] = poly
	for gd in lay["gates"]:
		for kx in ["x", "ox", "ix"]:
			gd[kx] = fx.call(int(gd[kx]))
		for ky in ["y", "oy", "iy"]:
			gd[ky] = fy.call(int(gd[ky]))
		gd["dir"] = (int(gd["dir"]) + 512) & 1023
	for tw in lay["towers"]:
		tw[0] = fx.call(int(tw[0]))
		tw[1] = fy.call(int(tw[1]))
		tw[4] = (int(tw[4]) + 512) & 1023
	for key in ["plaza", "agora"]:
		var pl: Array = lay[key]
		pl[0] = fx.call(int(pl[0]))
		pl[1] = fy.call(int(pl[1]))
	var cit: Dictionary = lay["cit"]
	if not cit.is_empty():
		cit["x"] = fx.call(int(cit["x"]))
		cit["y"] = fy.call(int(cit["y"]))
		var cpl: PackedInt32Array = cit["poly"]
		fpts.call(cpl, 0, cpl.size() / 2)
		cit["poly"] = cpl
	for s in lay["streets"]:
		fpts.call(s, 0, 2)
	for m in lay["mouths"]:
		m[0] = fx.call(int(m[0]))
		m[1] = fy.call(int(m[1]))
		m[2] = (int(m[2]) + 512) & 1023
	for list in [lay["buildings"], lay["fields"]]:
		for b in list:
			var x0: int = b[0]
			var y0: int = b[1]
			b[0] = fx.call(int(b[2]))
			b[1] = fy.call(int(b[3]))
			b[2] = fx.call(x0)
			b[3] = fy.call(y0)
	for b in lay["buildings"]:
		if int(b[6]) == SH_QUAD:
			fpts.call(b, 7, 4)
		elif int(b[6]) == SH_ROUND:
			fpts.call(b, 7, 1)
	for s in lay["segs"]:
		fpts.call(s, 0, 2)
		s[4] = (int(s[4]) + 512) & 1023
		fpts.call(s, 5, 6)
	if lay.has("post_veg"):
		for r in lay["post_veg"]:
			var x0: int = r[0]
			var y0: int = r[1]
			r[0] = fx.call(int(r[2]))
			r[1] = fy.call(int(r[3]))
			r[2] = fx.call(x0)
			r[3] = fy.call(y0)
	var sea: Dictionary = lay["sea"]
	if not sea.is_empty():
		var sg: Array = sea["gate"]
		if not sg.is_empty():
			fpts.call(sg, 0, 1)
			sg[2] = (int(sg[2]) + 512) & 1023
		for mo in sea["moles"]:
			fpts.call(mo, 0, 4)
		for fl in sea["flee"]:
			fpts.call(fl, 0, 1)
	lay["att_x"] = fx.call(int(lay["att_x"]))
	lay["att_y"] = fy.call(int(lay["att_y"]))
	for pc in lay.get("pieces", []):
		pc[1] = fx.call(int(pc[1]))
		pc[2] = fy.call(int(pc[2]))
		pc[3] = (int(pc[3]) + 512) & 1023
	if int(lay.get("west", 0)) != 0:
		_w_flip(lay, w_m, h_m)
	var nav: Dictionary = lay["nav"]
	var nxs: PackedInt32Array = nav["x"]
	var nys: PackedInt32Array = nav["y"]
	for k in nxs.size():
		nxs[k] = fx.call(nxs[k])
		nys[k] = fy.call(nys[k])
	nav["x"] = nxs
	nav["y"] = nys


# ------------------------------------------------ West open towns (phase W) --
# docs/DESIGN.md "West open towns (as built, pathing phase W)";
# docs/PATHING_SPEC.md section 7 and addendum 2. A West (Caribbean) European
# settlement with walls 0-2 (city key "west": 1; natives keep the oppidum,
# walls 3 the walled plans) is an open town over 30-55 % of the battle map: a
# band along the shore (or the top of the field inland) the field's width
# across, a waterfront quay, a winding high street through a plaza with the
# church and the governor's house, cross streets down to the landward edge
# (their ends are the street mouths), lanes between them; buildings by kind
# front the roads on irregular lots (uneven setbacks and gaps, small turns,
# wings, lean-tos, yard walls), denser at the quay and the plaza, thinning to
# shacks and plots at the edge; roads bend round rocks, cliffs, big trees and
# the fort, and along the contours; lots step with the slope. Walls 1: a
# harbour fort (a solid bastioned work beside the town on the shore, or on
# the high back corner inland); walls 2: the fort and a stake palisade along
# the landward edge (gaps at the roads). Cover by material: each building
# record carries its height (dm) and material (stone stops balls, timber
# lets some through: sim/battle_sim.gd), props (barrels, crates, carts) and
# low yard walls are small rock cells with their height. Everything from the
# seed with integer maths in a fixed order (the map is sim input).

const B_TAVERN := 7
const B_SHOP := 8
const B_STORE := 9       # food store, bodega
const B_WAREHOUSE := 10
const B_CHANDLER := 11
const B_GOVERNOR := 12
const B_SHACK := 13
const B_LEANTO := 14
const B_FORT := 15       # the harbour fort's core and bastions (solid)
const B_STAKES := 16     # a run of the stake palisade
const MAT_STONE := 0
const MAT_TIMBER := 1
const P_BARRELS := 0     # props (lay "props": [kind, x, y, angle, height dm])
const P_CRATES := 1
const P_CART := 2
const P_WELL := 3
const W_HW: Array[int] = [190, 245, 300]     # town half width by level (m)
const W_D: Array[int] = [150, 205, 255]      # band depth: top (shore) to the landward edge
const W_FW: Array[int] = [440, 560, 680]     # field width at least
const W_TOP := 48                            # canonical y of the town's top (about the shore)
const W_APPROACH := 95                       # landward edge to the attackers' front
const W_PAL_GAP := 2                         # a plan town's palisade (walls 2): its gap at a road this many 2 m cells wide
const W_LANE_CLEAR := 60                     # a plan town's fort this near the attackers' road (beyond its reach): the road goes round it
# The fort overwatches the plaza (docs/design/siege_and_towns.md "The fort overwatches the plaza (as built,
# 2026-11-05)"): a plan town's walled fort (walls 1-2) has its walk within OVW_REACH of the plaza's centre, the
# musketeers' fire-at-will reach (their volley range, 70 % of the musket's 120 m: battle_sim t_m_volley).
const OVW_REACH := 84
const OVW_AT := 72                           # a fort of its own by the plaza: its walk this far from the plaza's centre
const OVW_LM_GAP := 6                        # ... its ditch this far off another landmark's body or the church
const GLACIS_HW := 12                        # the glacis: houses kept this far either side of the line fort - plaza
const W_MAIN: Array[int] = [8, 10, 12]       # high street width
const W_QUAY: Array[int] = [12, 14, 16]      # quay width
const W_BACK := 7                            # an inland town's back street
const W_LANE := 6
const W_PLAZA: Array[int] = [18, 23, 28]     # plaza half size (a 36-56 m square)
const W_STEP := 10                           # road trace step (m)
const W_EDGE := 34                           # street graph: edges up to this long (the nodes are dense)
const W_PAD := 3                             # m kept between buildings (sides and back): no slivers
const W_SLOPE := 3                           # m of height across a lot at most
const W_STYLE := 4                           # the view's colonial style
# The harbour fort with an inside (slice 2c; docs/DESIGN.md "Forts and
# fighting from buildings"): a bastioned square, low thick walls.
const F_H: Array[int] = [24, 27, 30]         # half side of the trace's square (m) by level
const F_B: Array[int] = [13, 14, 15]         # a bastion's salient this far out from the corner (both axes)
const F_G := 9                               # its gorge (where the flank meets the curtain) this far from the corner ...
const F_F := 6                               # ... and its flank this long, square to the curtain
const F_T := 10                              # wall thickness (an earth-backed rampart faced in stone)
const F_PP := 2                              # outer parapet
const F_WALL_H := 6                          # walkway height above the ground
const F_WALLS := 2                           # the sim's wall level for the fort (gate, ladders, battlements)
const F_DITCH_GAP := 2                       # the ditch this far beyond the wall's outer face ...
const F_DITCH := 6                           # ... and this wide (land side; a causeway at each gate)
const B_MAGAZINE := 17                       # the fort's powder magazine (stone, vaulted)


## The view draws a layout with the West's kit (houses, props, yard walls, earth streets, palms): a West
## open town ("west") or the native lesson's ring village ("wring", _wr_fill). View only: the sim reads
## "west" alone (wt_on), so a ring village keeps the ring's rules.
static func west_kit(lay: Dictionary) -> bool:
	return int(lay.get("west", 0)) != 0 or int(lay.get("wring", 0)) != 0


## A West European open town (phase W) rather than a walled plan.
static func is_west(p: Dictionary) -> bool:
	return int(p.get("west", 0)) != 0 and int(p.get("walls", 0)) < 3 and int(p.get("founder", 0)) != CUL_CELTIC


## A West town's shore (MapGen.coast_params' layout, read by shore_y): along
## the town's top, gently sloping, bending beyond it.
static func west_coast(p: Dictionary, w_m: int) -> PackedInt32Array:
	var lv: int = p["level"]
	var rng := _rng(int(p["seed"]) * 13 + 211)
	var cx := (w_m / 2) & ~1
	return PackedInt32Array([W_TOP - 2, _rr(rng, -25, 25), cx, W_HW[lv] + 30, _rr(rng, -300, 300),
		_rr(rng, 3, 7), _r(rng, 1024), _rr(rng, 2, 4), _r(rng, 1024), W_TOP + W_D[lv] / 2])


## A West town's outline and fixed parameters (canonical frame), from the
## seed alone in a fixed order (shared with sim/terrain.gd: the plaza's and
## the fort's ground). Returns {cx, cy, r0, hw, dep, top, bot, cp (shore,
## coast only), the landward edge's waves, plaza px py hs, the high street's
## rail, fort {x, y, h, b, dir} (walls >= 1), vx vy (the outline), site}.
static func west_outline(p: Dictionary, kind: int, w_m: int) -> Dictionary:
	var level: int = p["level"]
	var walls: int = p["walls"]
	var coast: int = p["coast"]
	var sd: int = p["seed"]
	var rng := _rng(sd * 17 + 9)
	var cx := (w_m / 2) & ~1
	var hw: int = W_HW[level]
	var dep: int = W_D[level]
	var top := W_TOP
	var bot := top + dep
	var cp := west_coast(p, w_m) if coast != 0 else PackedInt32Array()
	var o := {"cx": cx, "cy": top + dep / 2, "r0": dep / 2, "hw": hw, "dep": dep, "top": top, "bot": bot,
		"cp": cp, "coast": coast, "site": site_of(kind, sd), "level": level}
	o["ba1"] = _rr(rng, 6, 14)
	o["bl1"] = _rr(rng, 140, 260)
	o["bp1"] = _r(rng, 1024)
	o["ba2"] = _rr(rng, 3, 7)
	o["bl2"] = _rr(rng, 50, 90)
	o["bp2"] = _r(rng, 1024)
	o["lean"] = _rr(rng, -40, 40)
	var hs: int = W_PLAZA[level]
	o["hs"] = hs
	o["px"] = cx + _rr(rng, -hw / 5, hw / 5)
	o["py"] = top + dep * (36 if coast != 0 else 44) / 100 + _rr(rng, -8, 8)
	o["ra1"] = _rr(rng, 9, 18)
	o["rl1"] = _rr(rng, 200, 320)
	o["rp1"] = _r(rng, 1024)
	o["ra2"] = _rr(rng, 3, 7)
	o["rl2"] = _rr(rng, 70, 120)
	o["rp2"] = _r(rng, 1024)
	var fside := 1 if _r(rng, 2) == 0 else -1
	var fh: int = F_H[level]
	var fb: int = F_B[level]
	var fjit := _rr(rng, -6, 6)
	o["fort"] = {}
	if walls >= 1:
		# (Slice 2c: a fort with an inside; the trace's square half side fh,
		# its bastions' salients fb out from the corners along both axes.)
		var fx := cx + fside * (hw - fh - fb - 10) + fjit
		var fy := top + fh + fb + 4
		var fdir := 0
		if coast != 0:
			fdir = FM.atan2_a(shore_y(cp, fx + 20) - shore_y(cp, fx - 20), 40)
			fy = shore_y(cp, fx) + fh + 1  # (its seaward curtain on the shore, the sea bastions in the water)
		o["fort"] = {"x": fx, "y": fy, "h": fh, "b": fb, "dir": fdir, "side": fside, "level": level,
			"ext": fh + fb + F_T / 2 + F_DITCH_GAP + F_DITCH + 4}
	# The outline: the top (the shore, or the top), the sides, the landward edge.
	var vx := PackedInt32Array()
	var vy := PackedInt32Array()
	var x := cx - hw
	while x < cx + hw:
		vx.append(x)
		vy.append(_w_top(o, x))
		x += 30
	vx.append(cx + hw)
	vy.append(_w_top(o, cx + hw))
	x = cx + hw
	while x > cx - hw:
		vx.append(x)
		vy.append(_w_bot(o, x))
		x -= 24
	vx.append(cx - hw)
	vy.append(_w_bot(o, cx - hw))
	o["vx"] = vx
	o["vy"] = vy
	o["x0"] = cx - hw
	o["x1"] = cx + hw
	if not tp_of(p).is_empty():
		_w_outline_tp(p, w_m, o)
	return o


## The town's top edge at x (the shore, or W_TOP inland).
static func _w_top(o: Dictionary, x: int) -> int:
	if int(o["coast"]) != 0:
		return shore_y(o["cp"], x)
	if o.has("tp_top"):
		var tt: PackedInt32Array = o["tp_top"]
		return tt[clampi(x, 0, tt.size() - 1)]
	return int(o["top"])


## The landward edge at x: two waves and a lean, rounded at the ends.
static func _w_bot(o: Dictionary, x: int) -> int:
	if o.has("tp_bot"):
		# (A town plan: the outline's landward side, held level beyond its ends.)
		var tb: PackedInt32Array = o["tp_bot"]
		var xx := clampi(x, int(o["x0"]), int(o["x1"]))
		return maxi(tb[clampi(xx, 0, tb.size() - 1)], _w_top(o, x) + 30)
	var cx: int = o["cx"]
	var d := x - cx
	var y: int = int(o["bot"]) + int(o["ba1"]) * FM.sin_a((d * 1024 / int(o["bl1"]) + int(o["bp1"])) & 1023) / FM.TRIG_ONE \
		+ int(o["ba2"]) * FM.sin_a((d * 1024 / int(o["bl2"]) + int(o["bp2"])) & 1023) / FM.TRIG_ONE \
		+ int(o["lean"]) * d / 1000
	var ex := absi(d) - (int(o["hw"]) - 44)
	if ex > 0:
		y -= ex * ex / 36
	return maxi(y, _w_top(o, x) + 30)


## The high street's line (y at x): through the plaza's middle, winding.
static func _w_rail(o: Dictionary, x: int) -> int:
	var px: int = o["px"]
	var f := func(xx: int) -> int:
		return int(o["ra1"]) * FM.sin_a((xx * 1024 / int(o["rl1"]) + int(o["rp1"])) & 1023) / FM.TRIG_ONE \
			+ int(o["ra2"]) * FM.sin_a((xx * 1024 / int(o["rl2"]) + int(o["rp2"])) & 1023) / FM.TRIG_ONE
	return int(o["py"]) + f.call(x) - f.call(px)


## Ground height (sim units) at (x, y) m: the nearest 4 m node (0 without).
static func _w_h(hgt: Dictionary, x: int, y: int) -> int:
	if hgt.is_empty() or int(hgt.get("on", 0)) == 0:
		return 0
	var nx := int(hgt["nx"])
	var ny := int(hgt["ny"])
	var h: PackedInt32Array = hgt["h"]
	return h[clampi((y + 2) / 4, 0, ny - 1) * nx + clampi((x + 2) / 4, 0, nx - 1)]


## No blocked cell (blk) within r m of (x, y), and well inside the field
## (`sat`: blk summed, (ow + 1) x (oh + 1); a box with none is free at once).
static func _w_free(blk: PackedByteArray, ow: int, oh: int, x: int, y: int, r: int,
		sat: PackedInt32Array = PackedInt32Array()) -> bool:
	if x < 4 or y < 4 or x > ow * 2 - 4 or y > oh * 2 - 4:
		return false
	if not sat.is_empty():
		var i0 := maxi((x - r) / 2, 0)
		var j0 := maxi((y - r) / 2, 0)
		var i1 := mini((x + r) / 2 + 1, ow)
		var j1 := mini((y + r) / 2 + 1, oh)
		var w1 := ow + 1
		if sat[j1 * w1 + i1] - sat[j0 * w1 + i1] - sat[j1 * w1 + i0] + sat[j0 * w1 + i0] == 0:
			return true
	var r2 := r * r * 10000
	for j in range(maxi((y - r) / 2, 0), mini((y + r) / 2 + 1, oh)):
		for i in range(maxi((x - r) / 2, 0), mini((x + r) / 2 + 1, ow)):
			var dx := i * 200 + 100 - x * 100
			var dy := j * 200 + 100 - y * 100
			if dx * dx + dy * dy <= r2 and blk[j * ow + i] != 0:
				return false
	return true


## A road from the last point of `pts` (x, y pairs, m) toward (gx, gy),
## W_STEP a step, bending round what `blk` marks (a free disc of hw + 1 m
## ahead), at most 96 angle units off the goal's bearing in one go and `wig`
## of random bend a step; with heights (`lvl` 1) a step costs its rise too,
## so the road keeps along the contours. Stops when nothing ahead is free.
static func _w_trace(wc: Dictionary, pts: PackedInt32Array, gx: int, gy: int, hw: int, lvl: int, wig: int) -> void:
	var blk: PackedByteArray = wc["blk"]
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var hgt: Dictionary = wc["hgt"]
	var rng: PackedInt32Array = wc["rng"]
	var sat: PackedInt32Array = wc.get("bsat", PackedInt32Array())
	var n := pts.size()
	var px := pts[n - 2]
	var py := pts[n - 1]
	var head := FM.atan2_a(gy - py, gx - px)
	if n >= 4:
		head = FM.atan2_a(py - pts[n - 3], px - pts[n - 4])
	var steps := FM.approx_len(gx - px, gy - py) * 2 / W_STEP + 4
	for it in steps:
		var dx := gx - px
		var dy := gy - py
		if FM.approx_len(dx, dy) <= W_STEP + 2:
			if _w_free(blk, ow, oh, gx, gy, hw + 1, sat):
				pts.append(gx)
				pts.append(gy)
			return
		var want := FM.atan2_a(dy, dx)
		if wig > 0:
			want = (want + _rr(rng, -wig, wig)) & 1023
		want = (head + clampi(FM.angle_diff(head, want), -96, 96)) & 1023
		var best := -1
		var best_s := 1 << 30
		var h0 := _w_h(hgt, px, py) if lvl != 0 else 0
		for q in 7:
			var off: int = [0, 40, -40, 90, -90, 150, -150][q]
			var a := (want + off) & 1023
			var qx := px + FM.cos_a(a) * W_STEP / FM.TRIG_ONE
			var qy := py + FM.sin_a(a) * W_STEP / FM.TRIG_ONE
			if not _w_free(blk, ow, oh, qx, qy, hw + 1, sat):
				continue
			var s := absi(off) * 4
			if lvl != 0:
				s += absi(_w_h(hgt, qx, qy) - h0) * 160 / M
			if s < best_s:
				best_s = s
				best = a
		if best < 0:
			return
		head = best
		px += FM.cos_a(best) * W_STEP / FM.TRIG_ONE
		py += FM.sin_a(best) * W_STEP / FM.TRIG_ONE
		pts.append(px)
		pts.append(py)


## A road through waypoints (x, y pairs): traced leg by leg.
static func _w_road(wc: Dictionary, way: PackedInt32Array, hw: int, lvl: int, wig: int) -> PackedInt32Array:
	var pts := PackedInt32Array([way[0], way[1]])
	for q in range(1, way.size() / 2):
		_w_trace(wc, pts, way[q * 2], way[q * 2 + 1], hw, lvl, wig)
	return pts


## Point at arc length s along polyline pts (cumulative lengths cum):
## [x, y, ex, ey] (m; the direction there, Q12).
static func _w_at(pts: PackedInt32Array, cum: PackedInt32Array, s: int) -> PackedInt32Array:
	var n := pts.size() / 2
	var k := 0
	while k < n - 2 and cum[k + 1] < s:
		k += 1
	var ax := pts[k * 2]
	var ay := pts[k * 2 + 1]
	var dx := pts[k * 2 + 2] - ax
	var dy := pts[k * 2 + 3] - ay
	var l := maxi(cum[k + 1] - cum[k], 1)
	var t := clampi(s - cum[k], 0, l)
	var ll := maxi(FM.isqrt(dx * dx + dy * dy), 1)
	return PackedInt32Array([ax + dx * t / l, ay + dy * t / l, dx * FM.TRIG_ONE / ll, dy * FM.TRIG_ONE / ll])


## Density 8-96 at (x, y): high at the top (the quay) and round the plaza,
## low at the landward edge and the town's ends.
static func _w_dens(wc: Dictionary, x: int, y: int) -> int:
	var o: Dictionary = wc["o"]
	var dep: int = o["dep"]
	var hw: int = o["hw"]
	var bv: PackedInt32Array = wc["botv"]
	var de := clampi((bv[clampi(x, 0, bv.size() - 1)] - y) * 100 / dep, 0, 100)
	var dp := FM.approx_len(x - int(o["px"]), y - int(o["py"]))
	var core := maxi(0, 100 - dp * 100 / maxi(hw * 6 / 10, 1))
	var side := clampi((hw - absi(x - int(o["cx"]))) * 100 / 60, 0, 100)
	var d := 30 + de * 42 / 100 + core * 34 / 100
	d = d * (50 + side * 50 / 100) / 100
	return clampi(d + [-6, 2, 8][int(o["level"])], 8, 96)


## A building kind for a lot on road kind rk (0 quay / back street, 1 high
## street, 2 cross street, 3 lane) at density dens.
static func _w_kind(rng: PackedInt32Array, rk: int, dens: int, coast: int) -> int:
	var r := _r(rng, 100)
	if dens < 34:
		return B_SHACK if r < 55 else B_HOUSE
	if rk == 0 and coast != 0:
		if r < 30:
			return B_WAREHOUSE
		if r < 48:
			return B_CHANDLER
		if r < 70:
			return B_TAVERN
		if r < 86:
			return B_STORE
		return B_HOUSE
	if rk == 1:
		if r < 26:
			return B_SHOP
		if r < 44:
			return B_TAVERN
		if r < 60:
			return B_STORE
		return B_HOUSE
	if rk == 3:
		return B_SHACK if r < 30 else B_HOUSE
	if r < 9:
		return B_SHOP
	if r < 18:
		return B_TAVERN
	if r < 26:
		return B_STORE
	if r < 30 and rk == 0:
		return B_WAREHOUSE
	if dens < 50 and r > 84:
		return B_SHACK
	return B_HOUSE


## Frontage, depth (m) and height (dm) of a building of kind kd.
static func _w_size(rng: PackedInt32Array, kd: int) -> Vector3i:
	match kd:
		B_SHACK:
			return Vector3i(_rr(rng, 5, 7), _rr(rng, 4, 6), _rr(rng, 27, 32))
		B_TAVERN:
			return Vector3i(_rr(rng, 10, 14), _rr(rng, 8, 11), _rr(rng, 55, 65))
		B_SHOP:
			return Vector3i(_rr(rng, 7, 10), _rr(rng, 7, 9), _rr(rng, 42, 50))
		B_STORE:
			return Vector3i(_rr(rng, 8, 12), _rr(rng, 7, 10), _rr(rng, 42, 50))
		B_WAREHOUSE:
			return Vector3i(_rr(rng, 14, 22), _rr(rng, 9, 13), _rr(rng, 60, 70))
		B_CHANDLER:
			return Vector3i(_rr(rng, 9, 13), _rr(rng, 7, 10), _rr(rng, 48, 55))
		B_GOVERNOR:
			return Vector3i(_rr(rng, 18, 22), _rr(rng, 13, 16), _rr(rng, 70, 80))
	return Vector3i(_rr(rng, 7, 11), _rr(rng, 6, 9), _rr(rng, 42, 52))


## Stone or timber for a building of kind kd (Spanish towns build more in
## masonry, the English, French and Dutch more in timber).
static func _w_mat(rng: PackedInt32Array, kd: int, founder: int) -> int:
	var pct := 45
	match kd:
		B_SHACK, B_LEANTO, B_STAKES:
			return MAT_TIMBER
		B_GOVERNOR, B_TEMPLE, B_FORT, B_BARRACKS:
			return MAT_STONE
		B_WAREHOUSE:
			pct = 70
		B_TAVERN:
			pct = 40
		B_CHANDLER:
			pct = 30
		B_HOUSE:
			pct = 60 if founder == CUL_LATIN else 35
	return MAT_STONE if _r(rng, 100) < pct else MAT_TIMBER


## Cells of a quad (corners in cm, 8 ints) as integer-metre corners and
## its cells: [xs (m), ys (m), cells].
static func _w_cells(q: PackedInt32Array, ow: int, oh: int) -> Array:
	var xs := PackedInt32Array()
	var ys := PackedInt32Array()
	for k in 4:
		xs.append((q[k * 2] + 50) / 100)
		ys.append((q[k * 2 + 1] + 50) / 100)
	return [xs, ys, _poly_cells(xs, ys, ow, oh)]


## A quad (cm) from front-left corner (ax, ay) cm: `fw` m along u, `fd` m
## along n (Q12 unit vectors), grown by `gs` m at the sides, `gb` m at the
## back and `gf` at the front.
static func _w_quad(ax: int, ay: int, ux: int, uy: int, nx: int, ny: int, fw: int, fd: int, gs: int, gb: int,
		gf: int = 0) -> PackedInt32Array:
	var x0 := ax - ux * gs * 100 / FM.TRIG_ONE - nx * gf * 100 / FM.TRIG_ONE
	var y0 := ay - uy * gs * 100 / FM.TRIG_ONE - ny * gf * 100 / FM.TRIG_ONE
	var lx := ux * (fw + 2 * gs) * 100 / FM.TRIG_ONE
	var ly := uy * (fw + 2 * gs) * 100 / FM.TRIG_ONE
	var dx := nx * (fd + gb + gf) * 100 / FM.TRIG_ONE
	var dy := ny * (fd + gb + gf) * 100 / FM.TRIG_ONE
	return PackedInt32Array([x0, y0, x0 + lx, y0 + ly, x0 + lx + dx, y0 + ly + dy, x0 + dx, y0 + dy])


## Quad q (cm; corners front-left, front-right, back-right, back-left
## along axes u, n) grown by g cm all round.
static func _w_grow(q: PackedInt32Array, ux: int, uy: int, nx: int, ny: int, g: int) -> PackedInt32Array:
	var out := q.duplicate()
	var su: Array[int] = [-1, 1, 1, -1]
	var sn: Array[int] = [-1, -1, 1, 1]
	for k in 4:
		out[k * 2] += (ux * su[k] + nx * sn[k]) * g / FM.TRIG_ONE
		out[k * 2 + 1] += (uy * su[k] + ny * sn[k]) * g / FM.TRIG_ONE
	return out


## Try to put a building (quad from front-left corner a, cm; axes u, n)
## where nothing else is: its cells inside the town, off the roads, the
## blocked ground and other buildings (`par`: one it may touch, its own
## parent), W_PAD m clear of other buildings at its sides and back, on
## ground that rises at most W_SLOPE across it. Returns the record (and
## marks it) or [].
static func _w_put(wc: Dictionary, ax: int, ay: int, ux: int, uy: int, nx: int, ny: int, fw: int, fd: int,
		kd: int, hd: int, mat: int, par: int) -> Array:
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var inside: PackedByteArray = wc["inside"]
	var keep: PackedByteArray = wc["keep"]
	var blk: PackedByteArray = wc["blk"]
	var own: PackedInt32Array = wc["own"]
	var obs: PackedByteArray = wc["obs"]
	var body := _w_quad(ax, ay, ux, uy, nx, ny, fw, fd, 0, 0)
	# (A quick look first: its middle and corners.)
	for k in 5:
		var qx := (body[0] + body[2] + body[4] + body[6]) / 400 if k == 4 else body[k * 2] / 100
		var qy := (body[1] + body[3] + body[5] + body[7]) / 400 if k == 4 else body[k * 2 + 1] / 100
		if qx < 0 or qy < 0 or qx >= ow * 2 or qy >= oh * 2:
			return []
		var qc := (qy / 2) * ow + qx / 2
		if inside[qc] == 0 or keep[qc] != 0 or blk[qc] != 0 or (own[qc] != 0 and own[qc] != par + 1):
			return []
	# (Its cells: those within 0.6 m of the drawn outline, so the drawing
	# never overhangs open ground a man can stand on.)
	var cells: PackedInt32Array = (_w_cells(_w_grow(body, ux, uy, nx, ny, 60), ow, oh) as Array)[2]
	if cells.size() < 4:
		return []
	for c in cells:
		if inside[c] == 0 or keep[c] != 0 or blk[c] != 0 or obs[c] != C_OPEN or (own[c] != 0 and own[c] != par + 1):
			return []
	var pad := _w_quad(ax, ay, ux, uy, nx, ny, fw, fd, W_PAD, W_PAD, W_PAD)
	var pc: Array = _w_cells(pad, ow, oh)
	for c in pc[2] as PackedInt32Array:
		if blk[c] != 0 or (own[c] != 0 and own[c] != par + 1):
			return []
	var xs := PackedInt32Array()
	var ys := PackedInt32Array()
	for k in 4:
		xs.append((body[k * 2] + 50) / 100)
		ys.append((body[k * 2 + 1] + 50) / 100)
	var hgt: Dictionary = wc["hgt"]
	if not hgt.is_empty():
		var lo := 1 << 40
		var hi := -(1 << 40)
		for k in 4:
			var hv := _w_h(hgt, xs[k], ys[k])
			lo = mini(lo, hv)
			hi = maxi(hi, hv)
		if hi - lo > W_SLOPE * M:
			return []
	var blds: Array = wc["buildings"]
	var idx := blds.size()
	for c in cells:
		own[c] = idx + 1
		obs[c] = C_BUILDING
	var rec: Array = [mini(mini(xs[0], xs[1]), mini(xs[2], xs[3])), mini(mini(ys[0], ys[1]), mini(ys[2], ys[3])),
		maxi(maxi(xs[0], xs[1]), maxi(xs[2], xs[3])), maxi(maxi(ys[0], ys[1]), maxi(ys[2], ys[3])),
		kd, W_STYLE, SH_QUAD, xs[0], ys[0], xs[1], ys[1], xs[2], ys[2], xs[3], ys[3], hd, mat]
	blds.append(rec)
	return rec


## A low wall (yard, garden) from (ax, ay) to (bx, by) cm: the 2 m cells
## within 0.8 m of it become rock-like cover 1.2-1.4 m high, where free.
## Returns true if any was laid.
static func _w_lowwall(wc: Dictionary, ax: int, ay: int, bx: int, by: int, par: int) -> bool:
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var inside: PackedByteArray = wc["inside"]
	var keep: PackedByteArray = wc["keep"]
	var blk: PackedByteArray = wc["blk"]
	var own: PackedInt32Array = wc["own"]
	var obs: PackedByteArray = wc["obs"]
	var cells := PackedInt32Array()
	for j in range(maxi((mini(ay, by) - 100) / 200, 0), mini((maxi(ay, by) + 100) / 200 + 1, oh)):
		for i in range(maxi((mini(ax, bx) - 100) / 200, 0), mini((maxi(ax, bx) + 100) / 200 + 1, ow)):
			if _seg_dist_cm(i * 200 + 100, j * 200 + 100, ax, ay, bx, by) <= 80:
				var c := j * ow + i
				if own[c] == par + 1 and obs[c] == C_BUILDING:
					continue  # (its own house: the wall runs on from it)
				if inside[c] == 0 or keep[c] != 0 or blk[c] != 0 or obs[c] != C_OPEN or (own[c] != 0 and own[c] != par + 1):
					return false
				# (Not within two cells of another building: no sliver beside it.)
				for dj in range(-2, 3):
					for di in range(-2, 3):
						var i2 := i + di
						var j2 := j + dj
						if i2 >= 0 and j2 >= 0 and i2 < ow and j2 < oh:
							var o2 := own[j2 * ow + i2]
							if o2 != 0 and o2 != par + 1:
								return false
				cells.append(c)
	if cells.size() < 2:
		return false
	for c in cells:
		obs[c] = C_ROCK
		own[c] = par + 1
	(wc["lowwalls"] as Array).append([(ax + 50) / 100, (ay + 50) / 100, (bx + 50) / 100, (by + 50) / 100, 13])
	return true


## A prop (barrels, crates, a cart) at (x, y) m turned to `ang`: its cell (a
## cart two, along ang) becomes rock-like cover of its height where open.
static func _w_prop(wc: Dictionary, kind: int, x: int, y: int, ang: int) -> void:
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var obs: PackedByteArray = wc["obs"]
	var blk: PackedByteArray = wc["blk"]
	var cells := PackedInt32Array()
	var n := 2 if kind == P_CART else 1
	for q in n:
		var qx := x + FM.cos_a(ang) * (q * 2 - (n - 1)) / FM.TRIG_ONE
		var qy := y + FM.sin_a(ang) * (q * 2 - (n - 1)) / FM.TRIG_ONE
		if qx < 2 or qy < 2 or qx >= ow * 2 - 2 or qy >= oh * 2 - 2:
			return
		var c := (qy / 2) * ow + qx / 2
		if obs[c] != C_OPEN or blk[c] != 0:
			return
		cells.append(c)
	for c in cells:
		obs[c] = C_ROCK
		blk[c] = 1
	var hd: int = [11, 12, 14, 10][kind]
	(wc["props"] as Array).append([kind, x, y, ang, hd])


## Lots along one road (both sides, a fixed order): buildings by kind and
## density, uneven gaps and setbacks, turned a little off the road and
## toward the contour on a slope; now and then a wing, a lean-to, a yard
## wall, barrels or a cart at the door.
static func _w_lots(wc: Dictionary, pts: PackedInt32Array, rw: int, rk: int) -> void:
	var rng: PackedInt32Array = wc["rng"]
	var hgt: Dictionary = wc["hgt"]
	var n := pts.size() / 2
	if n < 2:
		return
	var cum := PackedInt32Array([0])
	for k in range(1, n):
		cum.append(cum[k - 1] + FM.approx_len(pts[k * 2] - pts[k * 2 - 2], pts[k * 2 + 1] - pts[k * 2 - 1]))
	var total := cum[n - 1]
	var coast: int = (wc["o"] as Dictionary)["coast"]
	var founder: int = wc["founder"]
	for si in 2:
		var side := 1 if si == 0 else -1
		var s := _rr(rng, 1, 6)
		while s < total - 6:
			var pm := _w_at(pts, cum, s + 4)
			var dens := _w_dens(wc, pm[0], pm[1])
			if _r(rng, 100) >= dens + 26:
				s += _rr(rng, 4, 9)
				continue
			var kd := _w_kind(rng, rk, dens, coast)
			var sz := _w_size(rng, kd)
			var mat := _w_mat(rng, kd, founder)
			var sb := _r(rng, 2) + (100 - dens) / 35 + _r(rng, 1 + (100 - dens) / 25)
			var rot := _rr(rng, -14, 14) + (_rr(rng, -16, 16) if dens < 40 else 0)
			var gap := _rr(rng, 0, 2) + (100 - dens) / 15 + _r(rng, 1 + (100 - dens) / 12)
			var extra := _r(rng, 100)
			var placed: Array = []
			for tries in 2:
				var fw := sz.x if tries == 0 else sz.x * 3 / 4
				var fd := sz.y if tries == 0 else sz.y * 3 / 4
				if fw < 4 or fd < 4:
					break
				var p := _w_at(pts, cum, s + fw / 2)
				var ex := p[2]
				var ey := p[3]
				var a := FM.atan2_a(ey, ex)
				var r2 := rot
				var cd := Land.contour_at(hgt, p[0], p[1]) if not hgt.is_empty() else -1
				if cd >= 0:
					# Step with the slope: the nearer of the contour's axes.
					var best_d := 1 << 20
					for q in 4:
						var dd := FM.angle_diff(a, (cd + q * 256) & 1023)
						if absi(dd) < absi(best_d):
							best_d = dd
					r2 += clampi(best_d, -24, 24)
				var ua := (a + r2) & 1023
				var ux := FM.cos_a(ua)
				var uy := FM.sin_a(ua)
				var nx := -uy * side
				var ny := ux * side
				var snx := -ey * side
				var sny := ex * side
				# Front edge clear of the road whatever the turn.
				var off := rw * 50 + sb * 100 + 60 + fw * 50 * absi(FM.sin_a(r2 & 1023)) / FM.TRIG_ONE
				var fx := p[0] * 100 + snx * off / FM.TRIG_ONE - ux * fw * 50 / FM.TRIG_ONE
				var fy := p[1] * 100 + sny * off / FM.TRIG_ONE - uy * fw * 50 / FM.TRIG_ONE
				placed = _w_put(wc, fx, fy, ux, uy, nx, ny, fw, fd, kd, sz.z, mat, -1)
				if not placed.is_empty():
					var idx: int = (wc["buildings"] as Array).size() - 1
					_w_extras(wc, placed, idx, fx, fy, ux, uy, nx, ny, fw, fd, kd, extra, rw, sb, side, ex, ey)
					s += fw + gap
					break
			if placed.is_empty():
				s += 3


## The extras of a building just placed (record b, index idx, front-left
## corner f cm, axes u n, size fw x fd): a back wing (taverns, warehouses,
## big houses), a lean-to at a side, a yard wall behind, goods at the door.
static func _w_extras(wc: Dictionary, b: Array, idx: int, fx: int, fy: int, ux: int, uy: int, nx: int, ny: int,
		fw: int, fd: int, kd: int, roll: int, rw: int, sb: int, side: int, ex: int, ey: int) -> void:
	var rng: PackedInt32Array = wc["rng"]
	var founder: int = wc["founder"]
	var hd: int = b[15]
	var mat: int = b[16]
	if (kd == B_TAVERN or kd == B_WAREHOUSE or kd == B_GOVERNOR or (kd == B_HOUSE and fw >= 9)) and roll < 35:
		# An L: a wing at one back corner running back.
		var ww := maxi(fw * 45 / 100, 4)
		var wd := maxi(fd * 7 / 10, 4)
		var right := roll % 2 == 0
		# (A metre into the house: the two share their cells, no sliver.)
		var bx := fx + nx * (fd - 1) * 100 / FM.TRIG_ONE + (ux * (fw - ww) * 100 / FM.TRIG_ONE if right else 0)
		var by := fy + ny * (fd - 1) * 100 / FM.TRIG_ONE + (uy * (fw - ww) * 100 / FM.TRIG_ONE if right else 0)
		_w_put(wc, bx, by, ux, uy, nx, ny, ww, wd + 1, kd, hd - 6, mat, idx)
	elif kd != B_SHACK and roll >= 35 and roll < 55:
		# A lean-to against a side, toward the back.
		var right2 := roll % 2 == 0
		var ld := maxi(fd * 6 / 10, 3)
		var lx := fx + nx * (fd - ld) * 100 / FM.TRIG_ONE + (ux * (fw - 1) * 100 / FM.TRIG_ONE if right2 else -ux * 300 / FM.TRIG_ONE)
		var ly := fy + ny * (fd - ld) * 100 / FM.TRIG_ONE + (uy * (fw - 1) * 100 / FM.TRIG_ONE if right2 else -uy * 300 / FM.TRIG_ONE)
		_w_put(wc, lx, ly, ux, uy, nx, ny, 4, ld, B_LEANTO, 28, MAT_TIMBER, idx)
	if (kd == B_HOUSE or kd == B_GOVERNOR or kd == B_TAVERN) and _r(rng, 100) < (40 if founder == CUL_LATIN else 25):
		# A yard behind: its back wall and one side (the other side open).
		var yd := _rr(rng, 5, 8)
		var b0x := fx + nx * fd * 100 / FM.TRIG_ONE
		var b0y := fy + ny * fd * 100 / FM.TRIG_ONE
		var b1x := b0x + ux * fw * 100 / FM.TRIG_ONE
		var b1y := b0y + uy * fw * 100 / FM.TRIG_ONE
		var dxy := nx * yd * 100 / FM.TRIG_ONE
		var dyy := ny * yd * 100 / FM.TRIG_ONE
		if _w_lowwall(wc, b0x + dxy, b0y + dyy, b1x + dxy, b1y + dyy, idx):
			if _r(rng, 2) == 0:
				_w_lowwall(wc, b1x, b1y, b1x + dxy, b1y + dyy, idx)
			else:
				_w_lowwall(wc, b0x, b0y, b0x + dxy, b0y + dyy, idx)
	if (kd == B_TAVERN or kd == B_WAREHOUSE or kd == B_CHANDLER or kd == B_STORE) and rw >= 10 and _r(rng, 100) < 45:
		# Goods at the street's edge by the door.
		var snx := -ey * side
		var sny := ex * side
		var mx := fx + ux * fw * 50 / FM.TRIG_ONE
		var my := fy + uy * fw * 50 / FM.TRIG_ONE
		var back := sb * 100 + 60 + rw * 50 - 150
		var gx := (mx - snx * back / FM.TRIG_ONE + ux * _rr(rng, -250, 250) / FM.TRIG_ONE) / 100
		var gy := (my - sny * back / FM.TRIG_ONE + uy * _rr(rng, -250, 250) / FM.TRIG_ONE) / 100
		var pk := P_BARRELS if kd == B_TAVERN else (P_CRATES if _r(rng, 2) == 0 else P_CART)
		_w_prop(wc, pk, gx, gy, FM.atan2_a(ey, ex))


## The West open town (canonical frame) into `out`; appends the woods'
## exclusions to `excl`. Returns the layout (metres).
static func _city_west(p: Dictionary, kind: int, w_m: int, h_m: int, out: Dictionary, excl: Array,
		hgt: Dictionary, land_ok: bool, pal: int) -> Dictionary:
	var level: int = p["level"]
	var walls: int = p["walls"]
	var coast: int = p["coast"]
	var o := west_outline(p, kind, w_m)
	var tpm := o.has("tp")  # (a campaign town's shared plan: tp_geom)
	var rng := _rng(int(p["seed"]) * 29 + 11)
	var cx: int = o["cx"]
	var hw: int = o["hw"]
	var dep: int = o["dep"]
	var top: int = o["top"]
	var px: int = o["px"]
	var py: int = o["py"]
	var hs: int = o["hs"]
	var cp: PackedInt32Array = o["cp"]
	var ow := w_m / 2
	var oh := h_m / 2
	var nc := ow * oh
	var obs := PackedByteArray()
	obs.resize(nc)
	obs.fill(C_OPEN)
	var inside := PackedByteArray()
	inside.resize(nc)
	inside.fill(0)
	var keep := PackedByteArray()
	keep.resize(nc)
	keep.fill(0)
	var blk := PackedByteArray()
	blk.resize(nc)
	blk.fill(0)
	var own := PackedInt32Array()
	own.resize(nc)
	own.fill(0)
	var vx: PackedInt32Array = o["vx"]
	var vy: PackedInt32Array = o["vy"]
	_fill_poly(inside, ow, oh, vx, vy)
	var att_x := cx
	var att_y := int(o["bot"]) + W_APPROACH
	if tpm:
		# (A plan's fort standing in the attackers' road (Cartagena's San Felipe on the high ground before the
		# town): the approach is round it, on the side away from it (balance pass on plan maps).)
		var fo: Dictionary = o["fort"]
		if not fo.is_empty() and int(fo["y"]) > int(o["py"]) and absi(int(fo["x"]) - cx) < int(fo["ext"]) + W_LANE_CLEAR:
			var sg := 1 if cx >= int(fo["x"]) else -1
			att_x = clampi(int(fo["x"]) + sg * (int(fo["ext"]) + W_LANE_CLEAR), int(o["x0"]) + 40, int(o["x1"]) - 40)
	var hg: Dictionary = hgt if int(hgt.get("on", 0)) != 0 else {}
	var botv := PackedInt32Array()  # the landward edge's y at each metre
	for x in w_m + 1:
		botv.append(_w_bot(o, x))
	var wc := {"o": o, "rng": rng, "ow": ow, "oh": oh, "obs": obs, "inside": inside, "keep": keep, "blk": blk,
		"own": own, "hgt": hg, "buildings": [], "props": [], "lowwalls": [], "founder": int(p["founder"]), "botv": botv,
		"pieces": []}
	var blds: Array = wc["buildings"]
	# ---- the sea.
	if coast != 0:
		for i in ow:
			var sy := shore_y(cp, i * 2 + 1)
			for j in range(0, mini((sy - 1 + 1) / 2, oh)):
				obs[j * ow + i] = C_WATER
				blk[j * ow + i] = 1
	# ---- the fort (slice 2c): a bastioned trace with an inside: walls,
	# walkways, stairs, a gate toward the town, a sally port, the ditch on
	# the land side, a magazine and barracks on its parade.
	var fort: Dictionary = o["fort"]
	var fw := {}
	if not fort.is_empty():
		fw = _w_fort(wc, fort, coast)
		wc["fort_w"] = fw
		if tpm and int(o.get("glacis", 0)) != 0:
			_tp_glacis(wc, fort)
	var tp_roads: Array = []
	if tpm:
		tp_roads = _tp_west_marks(wc, p)
	# ---- landforms (rolling or rougher ground): the roads bend round them.
	var land := {}
	if land_ok and not hg.is_empty():
		var avoid: Array = [[px - hs - 10, py - hs - 10, px + hs + 10, py + hs + 10]]
		if not fort.is_empty():
			var fe0 := int(fort["ext"])
			avoid.append([int(fort["x"]) - fe0, int(fort["y"]) - fe0, int(fort["x"]) + fe0, int(fort["y"]) + fe0])
		for pc in wc["pieces"]:
			var pa: Array = pc
			var pr0 := int(pa[5]) + 8
			avoid.append([int(pa[1]) - pr0, int(pa[2]) - pr0, int(pa[1]) + pr0, int(pa[2]) + pr0])
		var gl0: PackedInt32Array = wc.get("glacis", PackedInt32Array())
		if gl0.size() == 4:
			avoid.append([mini(gl0[0], gl0[2]) - GLACIS_HW, mini(gl0[1], gl0[3]) - GLACIS_HW,
				maxi(gl0[0], gl0[2]) + GLACIS_HW, maxi(gl0[1], gl0[3]) + GLACIS_HW])
		var lctx := {"w_m": w_m, "h_m": h_m, "kind": kind, "pal": pal, "seed": int(p["seed"]) * 7 + 5,
			"hgt": hg, "obs": obs, "avoid": avoid, "ref": Vector2i(att_x, mini(att_y + 30, h_m - 8)),
			"excl": [[cx - hw - 20, 0, cx + hw + 20, top + W_QUAY[level] + 8], [att_x - 45, int(o["bot"]), att_x + 45, att_y + 120],
				[w_m * 10 / 100, att_y - 20, w_m * 90 / 100, h_m]]}
		if coast != 0:
			lctx["shore"] = cp
			lctx["sea_cliffs"] = 1 if int(o["site"]) != SITE_PLAIN or pal == PAL_ROCKY else 0
			lctx["sea_skip"] = [cx - hw - 30, cx + hw + 30]
		land = Land.place(lctx)
		var lc: PackedByteArray = land["cells"]
		for c in lc.size():
			if lc[c] != 0 and obs[c] == C_OPEN:
				obs[c] = lc[c]
				blk[c] = 1
		out["land_raw"] = land
	# ---- big trees in the town (ceibas, palm clumps): roads and lots go round.
	var post: Array = []
	var n_tr: int = [5, 8, 12][level]
	for k in n_tr * 3:
		if post.size() >= n_tr:
			break
		var tx := cx + _rr(rng, -hw + 20, hw - 20)
		var ty := _rr(rng, top + 24, int(o["bot"]) - 10)
		var c := (ty / 2) * ow + tx / 2
		if inside[c] == 0 or (absi(tx - px) < hs + 14 and absi(ty - py) < hs + 14) or not _w_free(blk, ow, oh, tx, ty, 6):
			continue
		var gl1: PackedInt32Array = wc.get("glacis", PackedInt32Array())
		if gl1.size() == 4 and _seg_dist_cm(tx * 100, ty * 100, gl1[0] * 100, gl1[1] * 100, gl1[2] * 100, gl1[3] * 100) \
				<= (GLACIS_HW + 4) * 100:
			continue  # (none on the fort's glacis)
		if not tpm and absi(ty - _w_rail(o, tx)) < 12:
			continue
		post.append([tx - 3, ty - 3, tx + 3, ty + 3, 2])
		_disc(blk, ow, oh, tx, ty, 3, 1)
	# (blk summed, for the roads' quick look: it does not change while they are traced.)
	var bsat := PackedInt32Array()
	bsat.resize((ow + 1) * (oh + 1))
	bsat.fill(0)
	for j in oh:
		var acc := 0
		for i in ow:
			acc += blk[j * ow + i]
			bsat[(j + 1) * (ow + 1) + i + 1] = bsat[j * (ow + 1) + i + 1] + acc
	wc["bsat"] = bsat
	# ---- roads: the quay (or an inland town's back street), the high street
	# through the plaza, cross streets down to the landward edge, lanes.
	var roads: Array = []   # [points, width, kind]
	var qw: int = W_QUAY[level] if coast != 0 else W_BACK
	var x0 := int(o["x0"]) - 14
	var x1 := int(o["x1"]) + 14
	if not fort.is_empty() and not tpm:
		if int(fort["side"]) < 0:
			x0 = int(fort["x"]) + int(fort["ext"]) + 4
		else:
			x1 = int(fort["x"]) - int(fort["ext"]) - 4
	elif not fort.is_empty() and int(fort.get("off", 0)) == 0 and coast != 0 \
			and int(fort["y"]) - shore_y(cp, int(fort["x"])) < int(fort["ext"]) + 10:
		# (A plan's fort on the shore: the quay stops short of its ground on its side of the plaza.)
		var frb := (int(fort["rr"]) if fort.has("tr") else (int(fort["h"]) + int(fort["b"])) * 142 / 100) + F_T / 2 + F_DITCH_GAP + F_DITCH + 6
		if int(fort["x"]) < px:
			x0 = maxi(x0, int(fort["x"]) + frb)
		else:
			x1 = mini(x1, int(fort["x"]) - frb)
	var qway := PackedInt32Array()
	var xq := x0
	while true:
		qway.append(xq)
		qway.append(_w_top(o, xq) + qw / 2 + (2 if coast != 0 else 6))
		if xq >= x1:
			break
		xq = mini(xq + 40, x1)
	if tpm:
		# (A plan's shore bends more than the generated: the quay from its first free point, through those.)
		var qf := PackedInt32Array()
		for q in qway.size() / 2:
			if _w_free(blk, ow, oh, qway[q * 2], qway[q * 2 + 1], qw / 2 + 1, bsat):
				qf.append(qway[q * 2])
				qf.append(qway[q * 2 + 1])
		qway = qf if qf.size() >= 4 else qway
	var quay := _w_road(wc, qway, qw / 2, 0, 0)
	roads.append([quay, qw, 0])
	var mw: int = W_MAIN[level]
	var mway := PackedInt32Array()
	var xm := cx - hw - 12
	var plaza_done := false
	if tpm:
		mway = _tp_main_way(o, p, w_m)
		xm = cx + hw + 13
	while xm <= cx + hw + 12:
		if not plaza_done and xm > px - 30:
			mway.append(px)
			mway.append(py)
			plaza_done = true
			xm = px + 30
			continue
		mway.append(xm)
		mway.append(_w_rail(o, xm))
		xm += 46
	if not tpm:
		mway.append(cx + hw + 12)
		mway.append(_w_rail(o, cx + hw + 12))
	var mpts := _w_road(wc, mway, mw / 2, 1, 0)
	roads.append([mpts, mw, 1])
	# ---- landmarks on the plaza (before the other roads, which bend round
	# them): the church on its seaward side (else the other), the governor's
	# house opposite, a guardhouse at a corner (each facing the plaza).
	for r in roads:
		var rp0: PackedInt32Array = r[0]
		for q in range(rp0.size() / 2 - 1):
			_keep_seg(keep, ow, oh, rp0[q * 2], rp0[q * 2 + 1], rp0[q * 2 + 2], rp0[q * 2 + 3], int(r[1]) / 2)
	_keep_rect(keep, ow, oh, px - hs, py - hs, px + hs, py + hs)
	var cw2: int = [16, 24, 30][level]
	var cd2: int = [8, 10, 12][level]
	var chd := 90 if level > 0 else 65
	var ch_n := false
	if tpm:
		ch_n = _tp_west_civic(wc, p, chd)
	else:
		ch_n = _w_landmark(wc, px + cw2 / 2, py - hs - 2, -1, 0, 0, -1, cw2, cd2, B_TEMPLE, chd, MAT_STONE)
		if not ch_n and not _w_landmark(wc, px - cw2 / 2, py + hs + 2, 1, 0, 0, 1, cw2, cd2, B_TEMPLE, chd, MAT_STONE):
			_w_landmark(wc, px - hs / 2 + cw2 / 2, py - hs - 2, -1, 0, 0, -1, cw2, cd2, B_TEMPLE, chd, MAT_STONE)
	if level >= 1:
		var gs := _w_size(rng, B_GOVERNOR)
		var gy0 := py + hs + 2 if ch_n else py - hs - 2
		var gny := 1 if ch_n else -1
		var placed_g := false
		for off in [0, hs / 2, -hs / 2]:
			if placed_g:
				break
			var gx0: int = px - gs.x / 2 + int(off) if gny > 0 else px + gs.x / 2 + int(off)
			placed_g = _w_landmark(wc, gx0, gy0, gny, 0, 0, gny, gs.x, gs.y, B_GOVERNOR, gs.z, MAT_STONE)
	var bld: Array = p["bld"]
	if bld.has(2):
		for cn in 4:
			var sxn := 1 if cn % 2 == 0 else -1
			var syn := 1 if cn < 2 else -1
			if _w_landmark(wc, px + sxn * (hs + 4) - (14 if sxn < 0 else 0), py + syn * (hs + 4) - (10 if syn < 0 else 0),
					1, 0, 0, 1, 14, 10, B_BARRACKS, 55, MAT_STONE):
				break
	# (Their ground blocked, a cell round, for the roads still to come; the
	# summed table again from the first row that changed.)
	var jmin := oh
	for b in blds:
		var a0: Array = b
		if int(a0[4]) == B_FORT:
			continue
		for cj in range(maxi(int(a0[1]) / 2 - 3, 0), mini(int(a0[3]) / 2 + 4, oh)):
			for ci in range(maxi(int(a0[0]) / 2 - 3, 0), mini(int(a0[2]) / 2 + 4, ow)):
				var hit := false
				for dj in range(-1, 2):
					for di in range(-1, 2):
						var ii := ci + di
						var jj := cj + dj
						if ii >= 0 and jj >= 0 and ii < ow and jj < oh and own[jj * ow + ii] != 0:
							hit = true
				if hit and blk[cj * ow + ci] == 0:
					blk[cj * ow + ci] = 1
					jmin = mini(jmin, cj)
	for j in range(jmin, oh):
		var acc2 := 0
		for i in ow:
			acc2 += blk[j * ow + i]
			bsat[(j + 1) * (ow + 1) + i + 1] = bsat[j * (ow + 1) + i + 1] + acc2
	# A second street along the town's lower half (towns and cities).
	if level >= 1:
		var lway := PackedInt32Array()
		var xl := cx - hw + _rr(rng, 30, 60)
		var xe := cx + hw - _rr(rng, 30, 60)
		var lf := _rr(rng, 58, 70)
		while xl < xe:
			lway.append(xl)
			lway.append(_w_rail(o, xl) + (_w_bot(o, xl) - _w_rail(o, xl)) * lf / 100 + _rr(rng, -10, 10))
			xl += _rr(rng, 40, 64)
		if lway.size() >= 4:
			var bpts := _w_road(wc, lway, 4, 1, 22)
			if bpts.size() >= 6:
				roads.append([bpts, 8, 1])
	# Cross streets.
	var cxs: Array = []
	var xc := cx - hw + _rr(rng, 14, 30)
	var crosses: Array = []
	var mouths: Array = []
	if tpm:
		_tp_west_streets(wc, p, tp_roads, roads, crosses, mouths, level)
		xc = int(o["x0"]) + _rr(rng, 14, 30)
	while xc < (int(o["x1"]) if tpm else cx + hw) - 14:
		cxs.append(xc)
		xc += _rr(rng, 50, 82) if level > 0 else _rr(rng, 58, 92)
	for k in cxs.size():
		var xk: int = cxs[k]
		if not fort.is_empty() and absi(xk - int(fort["x"])) < int(fort["ext"]) + 6 and not tpm:
			continue
		if tpm and _tp_near_mouth(mouths, xk, 30):
			continue
		var cw := 10 if absi(xk - px) < hs + 40 else (8 if k % 2 == 0 else 7)
		var ys := _w_top(o, xk) + qw / 2 + 2
		var yb := _w_bot(o, xk) + 22
		var ym := _w_rail(o, xk)
		# Upper part (quay to the high street) and lower part (on to the edge),
		# often a dog-leg apart where they meet the high street.
		var jog := 0 if _r(rng, 100) < 35 else _rr(rng, 8, 22) * (1 if _r(rng, 2) == 0 else -1)
		var xu := xk + _rr(rng, -14, 14)
		var cpts := PackedInt32Array()
		if _r(rng, 100) >= 22 or level == 0:
			var up := _w_road(wc, PackedInt32Array([xk, ys, xu, (ys + ym) / 2, xk, ym]), cw / 2, 1, 34)
			if up.size() >= 6:
				roads.append([up, cw, 2])
		var low := _w_road(wc, PackedInt32Array([xk + jog, ym, xk + jog + _rr(rng, -18, 18), (ym + yb) / 2,
			xk + jog + _rr(rng, -24, 24), yb]), cw / 2, 1, 34)
		cpts = low
		if tpm and (low.size() < 6 or low[low.size() - 1] < _w_bot(o, low[low.size() - 2]) + 6):
			# (A plan town: a cross street the town's landmarks or the fort stop short of the edge is traced from
			# the edge inward instead, so it still has its mouth (balance pass on plan maps).)
			var rv := _w_road(wc, PackedInt32Array([xk + jog, yb, xk + jog, (ym + yb) / 2, xk + jog, ym]), cw / 2, 1, 34)
			if rv.size() >= 6:
				cpts = PackedInt32Array()
				for q in range(rv.size() / 2 - 1, -1, -1):
					cpts.append(rv[q * 2])
					cpts.append(rv[q * 2 + 1])
		if cpts.size() < 6:
			continue
		roads.append([cpts, cw, 2])
		crosses.append(cpts)
		var n2 := cpts.size()
		if cpts[n2 - 1] >= _w_bot(o, cpts[n2 - 2]) + 6:
			mouths.append([cpts[n2 - 2], cpts[n2 - 1], FM.atan2_a(cpts[n2 - 1] - cpts[n2 - 3], cpts[n2 - 2] - cpts[n2 - 4])])
	# Lanes between neighbouring cross streets.
	if tpm:
		crosses.sort_custom(func(a, b): return (a as PackedInt32Array)[0] < (b as PackedInt32Array)[0])
	for k in range(crosses.size() - 1):
		var ca: PackedInt32Array = crosses[k]
		var cb: PackedInt32Array = crosses[k + 1]
		var nl := 1 + (1 if absi(cb[0] - ca[0]) > 64 else 0) + (1 if level == 2 else 0)
		for q in nl:
			if _r(rng, 100) < 28:
				continue
			var yl := top + dep * _rr(rng, 22, 88) / 100
			if absi(yl - py) < hs + 6:
				continue
			var a := _w_near_y(ca, yl)
			var b := _w_near_y(cb, yl + _rr(rng, -12, 12))
			if a.x < 0 or b.x < 0:
				continue
			var lpts := _w_road(wc, PackedInt32Array([a.x, a.y, (a.x + b.x) / 2, (a.y + b.y) / 2 + _rr(rng, -6, 6), b.x, b.y]),
				W_LANE / 2, 1, 30)
			if lpts.size() >= 6:
				roads.append([lpts, W_LANE, 3])
	# The high street's ends are mouths too (the town's sides).
	var mn := mpts.size()
	if mn >= 4 and not tpm:
		mouths.append([mpts[mn - 2], mpts[mn - 1], 0])
		mouths.append([mpts[0], mpts[1], 512])
	elif tpm:
		_tp_mouth(o, mpts, mouths)
	# Nearest the attackers' line first.
	mouths.sort_custom(func(a, b):
		var da := absi(int(a[0]) - att_x) + (400 if int(a[2]) == 0 or int(a[2]) == 512 else 0)
		var db := absi(int(b[0]) - att_x) + (400 if int(b[2]) == 0 or int(b[2]) == 512 else 0)
		return da < db or (da == db and int(a[0]) < int(b[0])))
	var streets: Array = []
	for r in roads:
		var rp: PackedInt32Array = r[0]
		var rw: int = r[1]
		for q in range(rp.size() / 2 - 1):
			streets.append([rp[q * 2], rp[q * 2 + 1], rp[q * 2 + 2], rp[q * 2 + 3], rw])
			_keep_seg(keep, ow, oh, rp[q * 2], rp[q * 2 + 1], rp[q * 2 + 2], rp[q * 2 + 3], rw / 2)
	_keep_rect(keep, ow, oh, px - hs, py - hs, px + hs, py + hs)
	wc.erase("bsat")
	# ---- buildings on lots along the roads (quay, high street, cross streets, lanes).
	if tpm:
		_tp_west_lots(wc, p, roads)
	for r in roads:
		_w_lots(wc, r[0], int(r[1]), int(r[2]))
	# ---- goods on the quay's sea side, a few carts on the wide streets.
	if coast != 0:
		var qn := quay.size() / 2
		var qcum := PackedInt32Array([0])
		for k in range(1, qn):
			qcum.append(qcum[k - 1] + FM.approx_len(quay[k * 2] - quay[k * 2 - 2], quay[k * 2 + 1] - quay[k * 2 - 1]))
		var sq := _rr(rng, 6, 16)
		while qn >= 2 and sq < qcum[qn - 1] - 6:
			var at := _w_at(quay, qcum, sq)
			var kx := P_BARRELS if _r(rng, 3) == 0 else (P_CRATES if _r(rng, 2) == 0 else P_CART)
			# (The sea side: toward smaller y.)
			var sgn := -1 if at[2] >= 0 else 1
			var ex2 := at[0] + (-at[3]) * sgn * (qw / 2 - 2) / FM.TRIG_ONE
			var ey2 := at[1] + at[2] * sgn * (qw / 2 - 2) / FM.TRIG_ONE
			_w_prop(wc, kx, ex2, ey2, FM.atan2_a(at[3], at[2]))
			sq += _rr(rng, 14, 30)
	# ---- the stake palisade along the landward edge (walls 2), gaps at the roads.
	if walls >= 2 and tpm:
		_tp_palisade(wc, o, keep, blk, obs, ow, oh)
	elif walls >= 2:
		var run: Array = []   # [cell column, cell row] of the run so far
		var prow := -1
		var i0 := (int(o["x0"]) + 30) / 2
		var i1 := (int(o["x1"]) - 30) / 2
		for ic in range(i0, i1 + 1):
			var row := (_w_bot(o, ic * 2 + 1) + 9) / 2
			if prow >= 0:
				row = clampi(row, prow - 1, prow + 1)  # (no diagonal leak between columns)
			prow = row
			var ok := row >= 0 and row + 1 < oh
			if ok:
				for dj in 2:
					var c2 := (row + dj) * ow + ic
					if keep[c2] != 0 or blk[c2] != 0 or obs[c2] != C_OPEN:
						ok = false
			if ok:
				run.append(Vector2i(ic, row))
			if (not ok or ic == i1) and run.size() >= 2:
				_w_stakes(wc, run)
			if not ok or ic == i1:
				run = []
	# ---- each building cell's height (dm, bits 0-6) and material (bit 7:
	# timber) for the sim's line of fire (cover by material).
	var bmat := PackedByteArray()
	bmat.resize(nc)
	bmat.fill(0)
	for c in nc:
		var k := own[c]
		if k > 0 and obs[c] == C_BUILDING and k <= blds.size():
			var rec: Array = blds[k - 1]
			bmat[c] = clampi(int(rec[15]), 1, 127) | (128 if int(rec[16]) == MAT_TIMBER else 0)
	# ---- the ground: town, roads, plaza, the sea, gardens at the edge.
	var veg: PackedByteArray = out["veg"]
	var vw: int = out["vw"]
	var vh: int = out["vh"]
	var fseed := int(p["seed"]) * 2654435761
	for j in vh:
		for i in vw:
			var oc := mini(j * 2 + 1, oh - 1) * ow + mini(i * 2 + 1, ow - 1)
			if inside[oc] == 0:
				continue
			veg[j * vw + i] |= V_URBAN
			if keep[oc] == 0 and own[oc] == 0 and obs[oc] == C_OPEN and blk[oc] == 0:
				var xm2 := i * 4 + 2
				var ym2 := j * 4 + 2
				if _w_dens(wc, xm2, ym2) < 46:
					var pid := ((xm2 / 12) * 7919 + (ym2 / 10) * 104729 + fseed) & 0x7FFFFFFF
					pid = ((pid ^ (pid >> 13)) * 0x5bd1e995) & 0x7FFFFFFF
					if (pid >> 7) % 10 < 4:
						veg[j * vw + i] |= V_FIELD
	for s in streets:
		_veg_seg(veg, vw, vh, s[0], s[1], s[2], s[3], s[4] / 2, V_ROAD)
	for j in range(maxi((py - hs) / 4, 0), mini((py + hs) / 4 + 1, vh)):
		for i in range(maxi((px - hs) / 4, 0), mini((px + hs) / 4 + 1, vw)):
			veg[j * vw + i] |= V_PLAZA
	if not fw.is_empty():
		# (The fort's ditch, drawn as the walled plans' is.)
		for j in vh:
			for i in vw:
				if obs[mini(j * 2 + 1, oh - 1) * ow + mini(i * 2 + 1, ow - 1)] == C_DITCH:
					veg[j * vw + i] |= V_DITCH
	var sea := {}
	if coast != 0:
		for i in vw:
			var sy2 := shore_y(cp, i * 4 + 2)
			for j in range(0, mini((sy2 - 2 + 3) / 4, vh)):
				veg[j * vw + i] |= V_WATER
		# Piers: timber jetties off the quay (scenery: the rules see the sea).
		var piers: Array = []
		var npi: int = [1, 2, 3][level]
		for k in npi * 3:
			if piers.size() >= npi:
				break
			var pxk := cx + _rr(rng, -hw + 30, hw - 30)
			if not fort.is_empty() and absi(pxk - int(fort["x"])) < int(fort["ext"]) + 10:
				continue
			var clash := false
			for pr in piers:
				if absi(int((pr as PackedInt32Array)[0]) - pxk) < 40:
					clash = true
			if clash:
				continue
			var sy3 := shore_y(cp, pxk)
			var pl := _rr(rng, 16, 30)
			piers.append(PackedInt32Array([pxk - 2, sy3 - pl, pxk + 2, sy3 - pl, pxk + 2, sy3 + 1, pxk - 2, sy3 + 1]))
		var yl := mini(shore_y(cp, 6) + 30, h_m - 8)
		var yr := mini(shore_y(cp, w_m - 6) + 30, h_m - 8)
		sea = {"gate": [], "moles": [], "flee": [[6, yl], [w_m - 6, yr]], "piers": piers}
		if tpm:
			# (A plan town: the ground the fort and the causeway stand on is no sea.)
			for j in vh:
				for i in vw:
					if (veg[j * vw + i] & V_WATER) != 0:
						var oc3 := mini(j * 2 + 1, oh - 1) * ow + mini(i * 2 + 1, ow - 1)
						if obs[oc3] == C_WATER:
							continue
						var near_f := not fort.is_empty() and FM.approx_len(i * 4 + 2 - int(fort["x"]), j * 4 + 2 - int(fort["y"])) \
							< int(fort["h"]) + int(fort["b"]) + F_T / 2
						if near_f or keep[oc3] != 0:
							veg[j * vw + i] &= ~V_WATER
	# ---- woods kept off the town, its approach and the attackers' ground.
	excl.append([cx - hw - 18, 0 if coast == 0 else top - 10, cx + hw + 18, int(o["bot"]) + 28])
	if tpm:
		if not fort.is_empty():
			var fe1 := int(fort["ext"]) + 12
			excl.append([int(fort["x"]) - fe1, int(fort["y"]) - fe1, int(fort["x"]) + fe1, int(fort["y"]) + fe1])
		for pc2 in wc["pieces"]:
			var pa2: Array = pc2
			var pr2 := int(pa2[5]) + 10
			excl.append([int(pa2[1]) - pr2, int(pa2[2]) - pr2, int(pa2[1]) + pr2, int(pa2[2]) + pr2])
	excl.append([att_x - 40, int(o["bot"]), att_x + 40, att_y + 120])
	excl.append([w_m * 10 / 100, att_y - 20, w_m * 90 / 100, h_m])
	# ---- the street graph.
	var lnodes: PackedInt32Array = land.get("nodes", PackedInt32Array())
	var nav := _w_graph(wc, roads, w_m, h_m, lnodes)
	out["obs"] = obs
	out["ow"] = ow
	out["oh"] = oh
	out["obs_on"] = 1
	out["city_on"] = 1
	var poly := PackedInt32Array()
	for k in vx.size():
		poly.append(vx[k])
		poly.append(vy[k])
	var has_f := not fw.is_empty()
	var lay := {"cx": cx, "cy": int(o["cy"]), "r0": int(o["r0"]), "level": level, "walls": F_WALLS if has_f else 0,
		"def": int(p["def"]),
		"seed": int(p["seed"]), "t": F_T if has_f else 0, "pp": F_PP if has_f else 0,
		"inner": F_T - F_PP - WALK_W if has_f else 0, "wall_h_m": F_WALL_H if has_f else 0,
		"build_h_m": BUILD_H[level], "poly": poly, "gates": fw.get("gates", []), "towers": [],
		"plaza": [px, py, hs, hs + CAPTURE_EXTRA], "agora": [px, py, hs], "cit": fw.get("cit", {}),
		"streets": streets, "mouths": mouths, "buildings": blds,
		"fields": [], "segs": fw.get("segs", []), "att_x": att_x, "att_y": att_y, "nav": nav,
		"gate_hp": GATE_HP[F_WALLS] if has_f else 0, "plan": int(p["plan"]), "site": int(o["site"]), "coast": coast,
		"ditch": 1 if has_f else 0,
		"sea": sea, "palisade": 0, "enclosed": 0,
		"founder": int(p["founder"]), "owner": int(p["owner"]), "banner": int(p["banner"]),
		"post_veg": post, "west": 1, "wwalls": walls, "props": wc["props"], "lowwalls": wc["lowwalls"],
		"fort": fort, "top": top, "bot": int(o["bot"]), "hw": hw, "bmat": bmat, "pieces": wc["pieces"],
		"tp": 1 if tpm else 0}
	out["city"] = lay
	return lay


# ------------------------------------------- the harbour fort (slice 2c) --
# docs/DESIGN.md "Forts and fighting from buildings". A square trace with a
# flanked bastion at each corner (curtain, flank, face, salient, face,
# flank), low thick walls (F_T, walkway F_WALL_H up), stairs up from the
# parade at every stretch's ends, the main gate in the curtain toward the
# town, a sally port in the far curtain, the ditch round the land faces
# (causeways at the gates), the powder magazine and the barracks on the
# parade, gun platforms at the four salients and on the seaward curtain.

## The trace's vertices in the fort's own frame (metres; x along the shore,
## y inland, the sea at -y): the north-east corner's five (gorge, flank,
## salient, flank, gorge) turned through the four corners, clockwise.
static func fort_trace(fh: int, fb: int) -> Array:
	var pat: Array[Vector2i] = [Vector2i(fh - F_G, -fh), Vector2i(fh - F_G, -fh - F_F), Vector2i(fh + fb, -fh - fb),
		Vector2i(fh + F_F, -fh + F_G), Vector2i(fh, -fh + F_G)]
	var out: Array = []
	for r in 4:
		for v in pat:
			var q := v
			for k in r:
				q = Vector2i(-q.y, q.x)
			out.append(q)
	return out


## Fort-frame point (metres, or cm with cm = 100) to the map's.
static func _f_w(fort: Dictionary, lx: int, ly: int, cm: int = 1) -> Vector2i:
	var cs := FM.cos_a(int(fort["dir"]))
	var sn := FM.sin_a(int(fort["dir"]))
	return Vector2i(int(fort["x"]) * cm + (cs * lx - sn * ly) / FM.TRIG_ONE,
		int(fort["y"]) * cm + (sn * lx + cs * ly) / FM.TRIG_ONE)


## A trace fort's corner towers as the sim builds them (_w_fort_tr: a round solid of the piece's tower radius on
## every vertex whose radius is over half the wall's thickness), [x, y, r, 0, 0] metres a tower (the layout's
## "towers" form); [] for the square fort and a trace without towers. Read by the view, which draws them as
## towers in place of the piece under the walls ("Portobelo and the fort's place").
static func fort_towers(fort: Dictionary) -> Array:
	var out: Array = []
	if fort.is_empty() or not fort.has("tr"):
		return out
	var tw := _tr_world(fort)
	var vx: PackedInt32Array = tw[0]
	var vy: PackedInt32Array = tw[1]
	var twr: Array = Array(fort["tw"])
	for k in mini(vx.size(), twr.size()):
		if int(twr[k]) > F_T / 2:
			out.append([vx[k], vy[k], int(twr[k]), 0, 0])
	return out


## Build the fort into the West town's grids (wc, _city_west's context):
## returns {"gates", "segs", "cit", "poly"} for the layout; adds its
## magazine and barracks to the buildings, its gun platforms to fort["guns"]
## ([x, y, facing] metres, the salients first) and its middle and gates to
## fort ("mx", "my").
static func _w_fort(wc: Dictionary, fort: Dictionary, coast: int) -> Dictionary:
	if fort.has("tr"):
		return _w_fort_tr(wc, fort, coast)
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var obs: PackedByteArray = wc["obs"]
	var keep: PackedByteArray = wc["keep"]
	var blk: PackedByteArray = wc["blk"]
	var fh: int = fort["h"]
	var fb: int = fort["b"]
	var fs: int = fort["side"]
	var fd: int = fort["dir"]
	var trc := fort_trace(fh, fb)
	var nv := trc.size()
	var vx := PackedInt32Array()
	var vy := PackedInt32Array()
	for v in trc:
		var w := _f_w(fort, (v as Vector2i).x, (v as Vector2i).y)
		vx.append(w.x)
		vy.append(w.y)
	var nc := ow * oh
	var fin := PackedByteArray()
	fin.resize(nc)
	fin.fill(0)
	_fill_poly(fin, ow, oh, vx, vy)
	var ed := _edges(vx, vy, int(fort["x"]), int(fort["y"]), false)
	var en_x: PackedInt32Array = ed["nx"]
	var en_y: PackedInt32Array = ed["ny"]
	var elen: PackedInt32Array = ed["len"]
	# Seaward edges (no ditch, no wall men set there by the scenario).
	var sea_x := FM.sin_a(fd)
	var sea_y := -FM.cos_a(fd)
	var esea := PackedInt32Array()
	for k in nv:
		var dot := (en_x[k] * sea_x + en_y[k] * sea_y) / FM.TRIG_ONE
		esea.append(1 if coast != 0 and dot > FM.TRIG_ONE * 55 / 100 else 0)
	var inner := F_T - F_PP - WALK_W
	# (The ground under it is open: whatever the shore cells were.)
	for c in nc:
		if fin[c] != 0 and obs[c] == C_WATER:
			obs[c] = C_OPEN
	_wall_band(obs, keep, fin, ow, oh, vx, vy, F_T, F_PP, inner)
	# Gates: the main gate in the curtain toward the town (the corner
	# pattern's fifth edge of each corner is a curtain: 4 east, 9 south, 14
	# west, 19 north), the sally port in the far one.
	var e_town := 14 if fs > 0 else 4
	var e_far := 4 if fs > 0 else 14
	if int(fort.get("e_town", -1)) >= 0:
		# (A town plan's fort out on the water: its gate to the shore, the causeway's.)
		e_town = int(fort["e_town"])
		e_far = (e_town + 10) % 20
	var gates: Array = []
	var g0 := _mk_gate(vx, vy, ed, e_town, elen[e_town] / 2, GATE_HW, 0, F_T, 1, 0, 1)
	g0["fort"] = 1
	gates.append(g0)
	var g1 := _mk_gate(vx, vy, ed, e_far, elen[e_far] / 2, POSTERN_HW, 0, F_T, 0, 1, 1)
	g1["fort"] = 1
	gates.append(g1)
	var dummy: Array = []
	for g in gates.size():
		_gate_raster(obs, keep, ow, oh, gates[g], g, ed, F_T, 0, dummy)
	# Walkway stretches and their stairs down to the parade.
	var cut := PackedInt32Array()
	for k in nv:
		var kk := k % 5
		cut.append(F_T / 2 + 2 if kk == 2 else (4 if kk == 1 or kk == 3 else 2))
	# (Not SEG_CIT: the fort's walls are the only walls a West town has, laddered as any.)
	var segs := _segments(vx, vy, ed, gates, cut, F_T, F_PP, inner, esea, 0, 1)
	_stairs(obs, fin, ow, oh, segs, F_T, inner)
	# The ditch round the land faces, causeways at both gates.
	_ditch(obs, fin, ow, oh, vx, vy, esea, gates, gates.size(), F_T / 2 + F_DITCH_GAP, F_T / 2 + F_DITCH_GAP + F_DITCH)
	# Its ground, the ditch and a margin are kept from the town's roads and lots.
	var rb := (fh + fb) * 142 / 100 + F_T / 2 + F_DITCH_GAP + F_DITCH + 3
	_disc(blk, ow, oh, int(fort["x"]), int(fort["y"]), rb, 1)
	for c in nc:
		if fin[c] != 0 or obs[c] == C_DITCH:
			blk[c] = 1
	# The parade: the barracks along the far curtain, the magazine in its
	# seaward corner (fronts to the parade).
	var ia := fh - F_T / 2 - RING_W - 1
	var bx0 := fs * (ia - 7)
	var by_lo := -ia + 8
	var by_hi := ia
	_w_fort_bld(wc, fort, bx0 * 100, ((by_lo + by_hi) / 2 + fs * (by_hi - by_lo) / 2) * 100, 0, -fs, fs, 0,
		by_hi - by_lo, 7, B_BARRACKS, 55, fin)
	_w_fort_bld(wc, fort, fs * (ia - 6) * 100, (-ia + 3 + fs * 3) * 100, 0, -fs, fs, 0, 6, 5, B_MAGAZINE, 45, fin)
	# Gun platforms: the salients (1 m in from the point, facing out along
	# the bastion's axis), then the seaward curtain (its walkway, facing the
	# sea; ports only).
	var guns: Array = []
	for r in 4:
		var sv: Vector2i = trc[r * 5 + 2]
		if coast != 0 and sv.y < 0:
			continue  # (the seaward bastions' guns look out to sea: the curtain's below stand for them)
		var sgx := 1 if sv.x > 0 else -1
		var sgy := 1 if sv.y > 0 else -1
		var p := _f_w(fort, sv.x - sgx, sv.y - sgy)
		var q := _f_w(fort, sv.x * 2, sv.y * 2)
		guns.append([p.x, p.y, FM.atan2_a(q.y - p.y, q.x - p.x)])
	if coast != 0:
		var nsea: int = 1
		for k in nsea:
			var lx := 0 if nsea == 1 else (-fh / 3 if k == 0 else fh / 3)
			var p2 := _f_w(fort, lx, -fh - 1)
			var q2 := _f_w(fort, lx, -fh - 40)
			guns.append([p2.x, p2.y, FM.atan2_a(q2.y - p2.y, q2.x - p2.x)])
	fort["guns"] = guns
	var poly := PackedInt32Array()
	for k in nv:
		poly.append(vx[k])
		poly.append(vy[k])
	var rc := fh + F_T / 2
	var cit := {"x": int(fort["x"]), "y": int(fort["y"]), "rc": rc, "poly": poly, "gate": 0, "fort": 1}
	return {"gates": gates, "segs": segs, "cit": cit, "poly": poly, "fin": fin}


## _w_fort on a landmark's own trace (fort "tr", _tp_fort_tr; docs/DESIGN.md "Forts and fighting from
## buildings", the trace of the piece): the same machinery on the piece's polygon. The walls follow its
## edges, its salients are the bastions (an acute one's narrow parade tip filled as rampart; stretches cut
## short of it so the walk turns it), the main gate in the middle of the piece's gate edge (its front), the
## sally port in the edge most nearly opposite (not on the sea), the ditch round the land edges, the
## barracks along the longest other edge and the magazine by the sally port's edge, guns on the landward
## salients (a flat-nosed bastion's on its nose) and on the most seaward edge; the parade's centre is the
## citadel's (cit) middle.
static func _w_fort_tr(wc: Dictionary, fort: Dictionary, coast: int) -> Dictionary:
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var obs: PackedByteArray = wc["obs"]
	var keep: PackedByteArray = wc["keep"]
	var blk: PackedByteArray = wc["blk"]
	var tw := _tr_world(fort)
	var vx: PackedInt32Array = tw[0]
	var vy: PackedInt32Array = tw[1]
	var nv := vx.size()
	var sal: Array = fort["sal"]
	var ang: Array = fort["ang"]
	var nc := ow * oh
	var fin := PackedByteArray()
	fin.resize(nc)
	fin.fill(0)
	_fill_poly(fin, ow, oh, vx, vy)
	var pcv: Array = fort["pc"]
	var pc := _f_w(fort, int(pcv[0]), int(pcv[1]))
	var ed := _edges(vx, vy, pc.x, pc.y, false)
	var en_x: PackedInt32Array = ed["nx"]
	var en_y: PackedInt32Array = ed["ny"]
	var ee_x: PackedInt32Array = ed["ex"]
	var ee_y: PackedInt32Array = ed["ey"]
	var elen: PackedInt32Array = ed["len"]
	# Seaward edges (no ditch, no wall men set there by the scenario): facing the sea, the map's -y.
	var esea := PackedInt32Array()
	for k in nv:
		esea.append(1 if coast != 0 and -en_y[k] > FM.TRIG_ONE * 55 / 100 else 0)
	var inner := F_T - F_PP - WALK_W
	for c in nc:
		if fin[c] != 0 and obs[c] == C_WATER:
			obs[c] = C_OPEN
	_wall_band(obs, keep, fin, ow, oh, vx, vy, F_T, F_PP, inner)
	# The piece's corner towers: round, on the line's corner (outside the walk and the parade: the walk
	# turns the corner through them).
	var twr: PackedInt32Array = fort["tw"]
	for k in nv:
		if twr[k] > F_T / 2:
			_bastion(obs, fin, ow, oh, vx[k], vy[k], twr[k], 0, 0)
	# An acute salient: the parade's tip narrower than 3 m is rampart (no pocket for men to be pushed into).
	for k in nv:
		var a := int(ang[k])
		if a >= 80 or int(sal[k]) != 1:
			continue
		var hlf := a * 512 / 360
		var sn := maxi(FM.sin_a(hlf), 1)
		var cs := FM.cos_a(hlf)
		var reach := (F_T * 50 * FM.TRIG_ONE + 150 * cs) / sn   # cm along the bisector from the point
		var kp := (k + nv - 1) % nv
		var bx := -(en_x[kp] + en_x[k])
		var by := -(en_y[kp] + en_y[k])
		var bl := maxi(FM.isqrt(bx * bx + by * by), 1)
		var r := reach / 100 + 2
		for j in range(maxi((vy[k] - r) / 2, 0), mini((vy[k] + r) / 2 + 1, oh)):
			for i in range(maxi((vx[k] - r) / 2, 0), mini((vx[k] + r) / 2 + 1, ow)):
				var c := j * ow + i
				if fin[c] == 0 or obs[c] != C_OPEN:
					continue
				var sd := ((i * 200 + 100 - vx[k] * 100) * bx + (j * 200 + 100 - vy[k] * 100) * by) / bl
				if sd > 0 and sd <= reach:
					obs[c] = C_WALL
					keep[c] = 1
	# Gates: the main gate in the middle of the piece's gate edge, the sally port in the edge most nearly
	# opposite it (12 m clear either side, not on the sea).
	var e_town: int = fort["tg"]
	var e_far := -1
	var best := -(1 << 40)
	for pass_n in 2:
		for k in nv:
			if k == e_town or (pass_n == 0 and (elen[k] < 2 * (POSTERN_HW + 10) or esea[k] != 0)):
				continue
			var sc := -(en_x[k] * en_x[e_town] + en_y[k] * en_y[e_town]) / FM.TRIG_ONE * 64 + elen[k]
			if sc > best:
				best = sc
				e_far = k
		if e_far >= 0:
			break
	var gates: Array = []
	var g0 := _mk_gate(vx, vy, ed, e_town, elen[e_town] / 2, GATE_HW, 0, F_T, 1, 0, 1)
	g0["fort"] = 1
	gates.append(g0)
	var g1 := _mk_gate(vx, vy, ed, e_far, elen[e_far] / 2, POSTERN_HW, 0, F_T, 0, 1, 1)
	g1["fort"] = 1
	gates.append(g1)
	var dummy: Array = []
	for g in gates.size():
		_gate_raster(obs, keep, ow, oh, gates[g], g, ed, F_T, 0, dummy)
	# Walkway stretches (cut short of the salients: an acute one's by its cotangent, so the stretches' ends
	# stay on the walk where it turns the point) and their stairs down to the parade.
	var cut := _tr_cuts(sal, ang, F_T)
	var segs := _segments(vx, vy, ed, gates, cut, F_T, F_PP, inner, esea, 0, 1)
	# (A slanted stretch's ends in whole metres can fall a cell inside the walk: that cell is walk.)
	for sg in segs:
		for e2 in 2:
			var c2 := clampi(int(sg[1 + e2 * 2]) / 2, 0, oh - 1) * ow + clampi(int(sg[e2 * 2]) / 2, 0, ow - 1)
			if obs[c2] == C_WALL:
				obs[c2] = C_WALK
	_stairs(obs, fin, ow, oh, segs, F_T, inner)
	_ditch(obs, fin, ow, oh, vx, vy, esea, gates, gates.size(), F_T / 2 + F_DITCH_GAP, F_T / 2 + F_DITCH_GAP + F_DITCH)
	var rb := int(fort["rr"]) + F_T / 2 + F_DITCH_GAP + F_DITCH + 3
	_disc(blk, ow, oh, int(fort["x"]), int(fort["y"]), rb, 1)
	for c in nc:
		if fin[c] != 0 or obs[c] == C_DITCH:
			blk[c] = 1
	# The parade: the barracks along the longest other edge, the magazine on the sally port's edge a
	# quarter along it (fronts to the parade).
	var e_bar := -1
	for k in nv:
		if k != e_town and k != e_far and (e_bar < 0 or elen[k] > elen[e_bar]):
			e_bar = k
	var din := F_T / 2 + RING_W + 1
	if e_bar >= 0 and elen[e_bar] >= 24:
		var bl2 := mini(elen[e_bar] * 45 / 100, 32)
		var mx := vx[e_bar] * 100 + ee_x[e_bar] * elen[e_bar] * 50 / FM.TRIG_ONE - en_x[e_bar] * (din + 7) * 100 / FM.TRIG_ONE
		var my := vy[e_bar] * 100 + ee_y[e_bar] * elen[e_bar] * 50 / FM.TRIG_ONE - en_y[e_bar] * (din + 7) * 100 / FM.TRIG_ONE
		_w_fort_bld_w(wc, mx - ee_x[e_bar] * bl2 * 50 / FM.TRIG_ONE, my - ee_y[e_bar] * bl2 * 50 / FM.TRIG_ONE,
			ee_x[e_bar], ee_y[e_bar], en_x[e_bar], en_y[e_bar], bl2, 7, B_BARRACKS, 55, fin)
	if elen[e_far] >= 24:
		var mx2 := vx[e_far] * 100 + ee_x[e_far] * elen[e_far] * 25 / FM.TRIG_ONE - en_x[e_far] * (din + 5) * 100 / FM.TRIG_ONE
		var my2 := vy[e_far] * 100 + ee_y[e_far] * elen[e_far] * 25 / FM.TRIG_ONE - en_y[e_far] * (din + 5) * 100 / FM.TRIG_ONE
		_w_fort_bld_w(wc, mx2 - ee_x[e_far] * 300 / FM.TRIG_ONE, my2 - ee_y[e_far] * 300 / FM.TRIG_ONE,
			ee_x[e_far], ee_y[e_far], en_x[e_far], en_y[e_far], 6, 5, B_MAGAZINE, 45, fin)
	# The parade is the open ground reached from inside the main gate; open ground inside the trace it does not reach
	# (a bastion's inside behind a narrow gorge, a corner a building shuts in) is filled as rampart (no
	# pocket the parade cannot reach).
	var seen := PackedByteArray()
	seen.resize(nc)
	seen.fill(0)
	var st := PackedInt32Array()
	var c0 := clampi(int(g0["iy"]) / 2, 0, oh - 1) * ow + clampi(int(g0["ix"]) / 2, 0, ow - 1)
	if obs[c0] == C_OPEN:
		seen[c0] = 1
		st.append(c0)
	while not st.is_empty():
		var c := st[st.size() - 1]
		st.resize(st.size() - 1)
		var ci := c % ow
		var cj := c / ow
		for dd in 4:
			var ni := ci + (1 if dd == 0 else (-1 if dd == 1 else 0))
			var nj := cj + (1 if dd == 2 else (-1 if dd == 3 else 0))
			if ni < 0 or nj < 0 or ni >= ow or nj >= oh:
				continue
			var n2 := nj * ow + ni
			if seen[n2] == 0 and fin[n2] != 0 and obs[n2] == C_OPEN:
				seen[n2] = 1
				st.append(n2)
	if seen[c0] != 0:
		# (filled to the walk's level, a bastion's terreplein: the rampart's inner face between it and the
		# walk too, where it does not border the parade.)
		var pk := PackedByteArray()
		pk.resize(nc)
		pk.fill(0)
		for c in nc:
			if fin[c] != 0 and obs[c] == C_OPEN and seen[c] == 0:
				obs[c] = C_WALK
				keep[c] = 1
				pk[c] = 1
				for dj in range(-1, 2):
					for di in range(-1, 2):
						var bi := clampi(c % ow + di, 0, ow - 1)
						var bj := clampi(c / ow + dj, 0, oh - 1)
						if obs[bj * ow + bi] == C_BUILDING:
							obs[c] = C_WALL  # (a cell shut in by a building on the parade: solid)
							pk[c] = 0
		for c in nc:
			if fin[c] == 0 or obs[c] != C_WALL:
				continue
			var ci := c % ow
			var cj := c / ow
			var near_pk := false
			var near_pd := false
			for dj in range(-2, 3):
				for di in range(-2, 3):
					var ni := ci + di
					var nj := cj + dj
					if ni < 0 or nj < 0 or ni >= ow or nj >= oh:
						continue
					if pk[nj * ow + ni] != 0:
						near_pk = true
					if absi(di) <= 1 and absi(dj) <= 1 and seen[nj * ow + ni] != 0:
						near_pd = true
			if near_pk and not near_pd:
				obs[c] = C_WALK
	# Gun platforms: the landward salients (2 m in from the point, or a flat nose's middle, facing out from
	# the parade's centre), then the most seaward edge (its walk, facing the sea; ports only).
	var guns: Array = []
	for k in nv:
		var sk := int(sal[k])
		if sk != 1 and sk != 2:
			continue
		var sx := vx[k]
		var sy := vy[k]
		if sk == 2:
			sx = (vx[k] + vx[(k + 1) % nv]) / 2
			sy = (vy[k] + vy[(k + 1) % nv]) / 2
		var dx := sx - pc.x
		var dy := sy - pc.y
		var l := maxi(FM.isqrt(dx * dx + dy * dy), 1)
		if coast != 0 and -dy * 100 > l * 55:
			continue  # (a seaward salient's gun looks out to sea: the sea edge's below stands for it)
		guns.append([sx - dx * 2 / l, sy - dy * 2 / l, FM.atan2_a(dy, dx)])
	if coast != 0:
		var ks := 0
		for k in nv:
			if en_y[k] < en_y[ks]:
				ks = k
		var lx := ((vx[ks] + vx[(ks + 1) % nv]) * FM.TRIG_ONE / 2 + en_x[ks] * 3 / 2) / FM.TRIG_ONE
		var ly := ((vy[ks] + vy[(ks + 1) % nv]) * FM.TRIG_ONE / 2 + en_y[ks] * 3 / 2) / FM.TRIG_ONE
		guns.append([lx, ly, FM.atan2_a(en_y[ks], en_x[ks])])
	fort["guns"] = guns
	var poly := PackedInt32Array()
	for k in nv:
		poly.append(vx[k])
		poly.append(vy[k])
	var cit := {"x": pc.x, "y": pc.y, "rc": int(fort["h"]) + F_T / 2, "poly": poly, "gate": 0, "fort": 1}
	return {"gates": gates, "segs": segs, "cit": cit, "poly": poly, "fin": fin}


## A trace's walkway cuts at its vertices (wall thickness t): a salient's t / 2 + 2 m, an acute one's by its
## cotangent (the stretches' ends stay on the walk where it turns the point; 18 m at most), another convex
## corner's 4 m, a flat nose's ends and a reflex corner's 2 m.
static func _tr_cuts(sal: Array, ang: Array, t: int) -> PackedInt32Array:
	var cut := PackedInt32Array()
	for k in sal.size():
		var a := int(ang[k])
		var sk := int(sal[k])
		if sk == 1 and a < 80:
			var hl := a * 512 / 360
			cut.append(clampi((t / 2 + 2) * FM.cos_a(hl) / maxi(FM.sin_a(hl), 1), t / 2 + 2, 18))
		elif sk == 1:
			cut.append(t / 2 + 2)
		else:
			cut.append(4 if a < 180 and sk == 0 else 2)
	return cut


## A building on a trace fort's parade (_w_fort_tr): front-left corner (ax, ay) cm on the map, along the unit
## (ux, uy) Q12 fw m, into it along (nx, ny) Q12 fd m (toward the wall: its front faces the parade), kind kd,
## height hd (dm), stone; its cells within 0.6 m of the drawing, inside the fort (fin) on open ground only.
static func _w_fort_bld_w(wc: Dictionary, ax: int, ay: int, ux: int, uy: int, nx: int, ny: int, fw: int, fd: int,
		kd: int, hd: int, fin: PackedByteArray) -> void:
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var obs: PackedByteArray = wc["obs"]
	var own: PackedInt32Array = wc["own"]
	var blds: Array = wc["buildings"]
	var body := _w_quad(ax, ay, ux, uy, nx, ny, fw, fd, 0, 0)
	var cells: PackedInt32Array = (_w_cells(_w_grow(body, ux, uy, nx, ny, 60), ow, oh) as Array)[2]
	var idx := blds.size()
	var n_ok := 0
	for c in cells:
		if fin[c] != 0 and obs[c] == C_OPEN:
			obs[c] = C_BUILDING
			own[c] = idx + 1
			n_ok += 1
	if n_ok == 0:
		return
	var xs := PackedInt32Array()
	var ys := PackedInt32Array()
	for k in 4:
		xs.append((body[k * 2] + 50) / 100)
		ys.append((body[k * 2 + 1] + 50) / 100)
	blds.append([mini(mini(xs[0], xs[1]), mini(xs[2], xs[3])), mini(mini(ys[0], ys[1]), mini(ys[2], ys[3])),
		maxi(maxi(xs[0], xs[1]), maxi(xs[2], xs[3])), maxi(maxi(ys[0], ys[1]), maxi(ys[2], ys[3])),
		kd, W_STYLE, SH_QUAD, xs[0], ys[0], xs[1], ys[1], xs[2], ys[2], xs[3], ys[3], hd, MAT_STONE])


## A building on the fort's parade: quad from front-left corner (ax, ay)
## cm in the fort's frame, along u (Q12 units given as -1 / 0 / 1), into it
## along n, fw x fd m, kind kd, height hd (dm), stone; its cells within 0.6
## m of the drawing, inside the fort (fin) on open ground only.
static func _w_fort_bld(wc: Dictionary, fort: Dictionary, ax: int, ay: int, ux: int, uy: int, nx: int, ny: int,
		fw: int, fd: int, kd: int, hd: int, fin: PackedByteArray) -> void:
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var obs: PackedByteArray = wc["obs"]
	var own: PackedInt32Array = wc["own"]
	var blds: Array = wc["buildings"]
	var lq := PackedInt32Array([ax, ay, ax + ux * fw * 100, ay + uy * fw * 100,
		ax + ux * fw * 100 + nx * fd * 100, ay + uy * fw * 100 + ny * fd * 100, ax + nx * fd * 100, ay + ny * fd * 100])
	var body := PackedInt32Array()
	for k in 4:
		var w := _f_w(fort, lq[k * 2], lq[k * 2 + 1], 100)
		body.append(w.x)
		body.append(w.y)
	var cs := FM.cos_a(int(fort["dir"]))
	var sn := FM.sin_a(int(fort["dir"]))
	var wux := cs * ux - sn * uy
	var wuy := sn * ux + cs * uy
	var wnx := cs * nx - sn * ny
	var wny := sn * nx + cs * ny
	var cells: PackedInt32Array = (_w_cells(_w_grow(body, wux, wuy, wnx, wny, 60), ow, oh) as Array)[2]
	var idx := blds.size()
	var n_ok := 0
	for c in cells:
		if fin[c] != 0 and obs[c] == C_OPEN:
			obs[c] = C_BUILDING
			own[c] = idx + 1
			n_ok += 1
	if n_ok == 0:
		return
	var xs := PackedInt32Array()
	var ys := PackedInt32Array()
	for k in 4:
		xs.append((body[k * 2] + 50) / 100)
		ys.append((body[k * 2 + 1] + 50) / 100)
	blds.append([mini(mini(xs[0], xs[1]), mini(xs[2], xs[3])), mini(mini(ys[0], ys[1]), mini(ys[2], ys[3])),
		maxi(maxi(xs[0], xs[1]), maxi(xs[2], xs[3])), maxi(maxi(ys[0], ys[1]), maxi(ys[2], ys[3])),
		kd, W_STYLE, SH_QUAD, xs[0], ys[0], xs[1], ys[1], xs[2], ys[2], xs[3], ys[3], hd, MAT_STONE])


## The point of polyline pts nearest height y (its y within 12 m), or (-1, -1).
static func _w_near_y(pts: PackedInt32Array, y: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 13
	for q in pts.size() / 2:
		var d := absi(pts[q * 2 + 1] - y)
		if d < bd:
			bd = d
			best = Vector2i(pts[q * 2], pts[q * 2 + 1])
	return best


## A landmark: a building square to the plaza, its front-left corner at
## (x0, y0) m, w along (ux, uy) and d back along (nx, ny) (unit axes), where free.
static func _w_landmark(wc: Dictionary, x0: int, y0: int, ux: int, uy: int, nx: int, ny: int, w: int, d: int,
		kd: int, hd: int, mat: int) -> bool:
	return not _w_put(wc, x0 * 100, y0 * 100, ux * FM.TRIG_ONE, uy * FM.TRIG_ONE, nx * FM.TRIG_ONE, ny * FM.TRIG_ONE,
		w, d, kd, hd, mat, -1).is_empty()


## A run of the stake palisade ([cell column, cell row] each, 2 m cells):
## two cells deep in each column; a building record (2 m thick, inside its
## cells) for each stretch on one row, so the drawn stakes and the blocked
## cells agree (the gaps are the roads).
static func _w_stakes(wc: Dictionary, run: Array) -> void:
	var ow: int = wc["ow"]
	var obs: PackedByteArray = wc["obs"]
	var own: PackedInt32Array = wc["own"]
	var blds: Array = wc["buildings"]
	var q := 0
	while q < run.size():
		var a: Vector2i = run[q]
		var e := q
		while e + 1 < run.size() and (run[e + 1] as Vector2i).y == a.y and e - q < 7:
			e += 1
		var b: Vector2i = run[e]
		var idx := blds.size()
		for k in range(q, e + 1):
			var pt: Vector2i = run[k]
			for dj in 2:
				var c := (pt.y + dj) * ow + pt.x
				obs[c] = C_BUILDING
				own[c] = idx + 1
		var x0 := a.x * 2
		var x1 := b.x * 2 + 2
		var y0 := a.y * 2 + 1
		var y1 := a.y * 2 + 3
		blds.append([x0, y0, x1, y1, B_STAKES, W_STYLE, SH_QUAD, x0, y0, x1, y0, x1, y1, x0, y1, 26, MAT_TIMBER])
		q = e + 1


## The West town's street graph: nodes along every road (about 20 m apart),
## the plaza and its corners, a line outside the landward edge, a 48 m
## lattice over the open ground round the town, round the fort and the
## landforms; edges between nodes up to EDGE_MAX apart with a clear line
## 3 m wide (candidates from 48 m buckets, in index order), then the pieces
## joined. Returns {"x", "y", "gate", "e0", "to", "w"} as _nav_graph.
static func _w_graph(wc: Dictionary, roads: Array, w_m: int, h_m: int, lnodes: PackedInt32Array) -> Dictionary:
	var obs: PackedByteArray = wc["obs"]
	var inside: PackedByteArray = wc["inside"]
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var o: Dictionary = wc["o"]
	var nx := PackedInt32Array()
	var ny := PackedInt32Array()
	var ng := PackedInt32Array()
	var gb := {}   # 8 m buckets of the nodes (merge test)
	var add := func(x: int, y: int) -> int:
		if x < 4 or y < 4 or x > w_m - 4 or y > h_m - 4:
			return -1
		if obs[mini(y / 2, oh - 1) * ow + mini(x / 2, ow - 1)] != C_OPEN:
			return -1
		for bj in range(y / 8 - 1, y / 8 + 2):
			for bi in range(x / 8 - 1, x / 8 + 2):
				for q in gb.get(bj * 4096 + bi, []):
					if absi(nx[q] - x) < 4 and absi(ny[q] - y) < 4:
						return q
		nx.append(x)
		ny.append(y)
		ng.append(-1)
		var key := (y / 8) * 4096 + x / 8
		if not gb.has(key):
			gb[key] = []
		(gb[key] as Array).append(nx.size() - 1)
		return nx.size() - 1
	var px: int = o["px"]
	var py: int = o["py"]
	var hs: int = o["hs"]
	add.call(px, py)
	for c in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		add.call(px + c.x * (hs - 3), py + c.y * (hs - 3))
	for r in roads:
		var rp: PackedInt32Array = r[0]
		var n := rp.size() / 2
		for q in n:
			if q % 2 == 0 or q == n - 1:
				add.call(rp[q * 2], rp[q * 2 + 1])
	var hw: int = o["hw"]
	var cx: int = o["cx"]
	var xo := cx - hw - 20
	while xo <= cx + hw + 20:
		add.call(xo, _w_bot(o, clampi(xo, cx - hw, cx + hw)) + 16)
		xo += 26
	var fort: Dictionary = o["fort"]
	var gate_links: Array = []  # [gate node, outside node, inside node]
	if not fort.is_empty():
		var rr := (int(fort["rr"]) if fort.has("tr") else (int(fort["h"]) + int(fort["b"])) * 142 / 100) + F_T / 2 + F_DITCH_GAP + F_DITCH + 5
		for k in 8:
			add.call(int(fort["x"]) + FM.cos_a(k * 128) * rr / FM.TRIG_ONE, int(fort["y"]) + FM.sin_a(k * 128) * rr / FM.TRIG_ONE)
		var fw: Dictionary = wc.get("fort_w", {})
		if not fw.is_empty():
			# (Slice 2c.) Each gate: its outside, the gate itself (a node of
			# that gate: a shut gate cuts exactly it) and its inside; the
			# parade every 8 m and the foot of each stair.
			var fgates: Array = fw["gates"]
			for g in fgates.size():
				var gd: Dictionary = fgates[g]
				var n_o: int = add.call(int(gd["ox"]), int(gd["oy"]))
				nx.append(int(gd["x"]))
				ny.append(int(gd["y"]))
				ng.append(g)
				var n_g := nx.size() - 1
				var n_i: int = add.call(int(gd["ix"]), int(gd["iy"]))
				gate_links.append([n_g, n_o, n_i])
			var fin: PackedByteArray = fw["fin"]
			var fr := int(fort["rr"]) if fort.has("tr") else int(fort["h"])
			var ly := -fr
			while ly <= fr:
				var lx := -fr
				while lx <= fr:
					var w := _f_w(fort, lx, ly)
					if w.x > 0 and w.y > 0 and w.x < w_m and w.y < h_m and fin[mini(w.y / 2, oh - 1) * ow + mini(w.x / 2, ow - 1)] != 0:
						add.call(w.x, w.y)
					lx += 8
				ly += 8
			for sg in fw["segs"]:
				for e2 in 2:
					add.call(int(sg[9 + e2 * 6]), int(sg[10 + e2 * 6]))
	for q in lnodes.size() / 2:
		add.call(lnodes[q * 2], lnodes[q * 2 + 1])
	# Inside the town: the open ground between the lots (yards, gardens, the
	# backs of the blocks) every 16 m where a man stands 2 m clear, so a unit
	# anywhere in the town sees a node.
	var keep: PackedByteArray = wc["keep"]
	var iy := int(o["top"]) + 8
	while iy < int(o["bot"]) + 8:
		var ix := cx - hw + 8
		while ix < cx + hw:
			var c0 := mini(iy / 2, oh - 1) * ow + mini(ix / 2, ow - 1)
			if inside[c0] != 0 and keep[c0] == 0:
				var clear := true
				for dj in range(-1, 2):
					for di in range(-1, 2):
						var ii := ix / 2 + di
						var jj := iy / 2 + dj
						if ii < 0 or jj < 0 or ii >= ow or jj >= oh or obs[jj * ow + ii] != C_OPEN:
							clear = false
				if clear:
					add.call(ix, iy)
			ix += 16
		iy += 16
	var gy := FIELD_STEP / 2
	while gy < h_m:
		var gx := FIELD_STEP / 2
		while gx < w_m:
			if inside[mini(gy / 2, oh - 1) * ow + mini(gx / 2, ow - 1)] == 0:
				add.call(gx, gy)
			gx += FIELD_STEP
		gy += FIELD_STEP
	# Edges.
	var n2 := nx.size()
	var bk := {}
	for a in n2:
		var key := (ny[a] / W_EDGE) * 4096 + nx[a] / W_EDGE
		if not bk.has(key):
			bk[key] = []
		(bk[key] as Array).append(a)
	var adj: Array = []
	for a in n2:
		adj.append([])
	for a in n2:
		var cand: Array[int] = []
		var bi := nx[a] / W_EDGE
		var bj := ny[a] / W_EDGE
		for dj in range(-1, 2):
			for di in range(-1, 2):
				for b in bk.get((bj + dj) * 4096 + bi + di, []):
					if int(b) > a:
						cand.append(int(b))
		cand.sort()
		for b in cand:
			var dx := nx[b] - nx[a]
			var dy := ny[b] - ny[a]
			var l2 := dx * dx + dy * dy
			if l2 > W_EDGE * W_EDGE:
				continue
			if not _clear_fat(obs, ow, oh, nx[a], ny[a], nx[b], ny[b], ng[a] if ng[a] >= 0 else ng[b]):
				continue
			var w := FM.isqrt(l2 * 64)
			(adj[a] as Array).append([b, w])
			(adj[b] as Array).append([a, w])
	# A fort gate always joins its own outside and inside points.
	for gl in gate_links:
		var n_g: int = gl[0]
		for sd in [1, 2]:
			var n_s: int = gl[sd]
			if n_s < 0 or n_s == n_g:
				continue
			var linked := false
			for e in adj[n_g]:
				if int(e[0]) == n_s:
					linked = true
			if not linked:
				var dx2 := nx[n_s] - nx[n_g]
				var dy2 := ny[n_s] - ny[n_g]
				var w2 := FM.isqrt((dx2 * dx2 + dy2 * dy2) * 64)
				(adj[n_g] as Array).append([n_s, w2])
				(adj[n_s] as Array).append([n_g, w2])
	_w_join(obs, ow, oh, nx, ny, adj)
	var e0 := PackedInt32Array()
	var to := PackedInt32Array()
	var ww := PackedInt32Array()
	for a in n2:
		e0.append(to.size())
		for e in adj[a]:
			to.append(int(e[0]))
			ww.append(int(e[1]))
	e0.append(to.size())
	return {"x": nx, "y": ny, "gate": ng, "e0": e0, "to": to, "w": ww}


## Join the pieces of a West town's graph to the piece of node 0 (the
## plaza): each other piece, in order of its first node, by the shortest
## clear line (of its 12 shortest pairs within 64 m) to a node already
## joined; a piece that finds none stays apart (a yard no line reaches).
## Up to three rounds (a piece may reach the main one through another).
static func _w_join(obs: PackedByteArray, ow: int, oh: int, nx: PackedInt32Array, ny: PackedInt32Array, adj: Array) -> void:
	var n := nx.size()
	if n == 0:
		return
	var comp := PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var nc := 0
	for s0 in n:
		if comp[s0] >= 0:
			continue
		comp[s0] = nc
		var stack: Array[int] = [s0]
		while not stack.is_empty():
			var v: int = stack.pop_back()
			for e in adj[v]:
				var b: int = e[0]
				if comp[b] < 0:
					comp[b] = nc
					stack.append(b)
		nc += 1
	if nc <= 1:
		return
	var joined := PackedByteArray()
	joined.resize(nc)
	joined.fill(0)
	joined[comp[0]] = 1
	var bk := {}
	for a in n:
		var key := (ny[a] / 64) * 4096 + nx[a] / 64
		if not bk.has(key):
			bk[key] = []
		(bk[key] as Array).append(a)
	for rnd in 3:
		var progress := false
		for c in nc:
			if joined[c] != 0:
				continue
			var pd := PackedInt64Array()
			var pa := PackedInt32Array()
			var pb := PackedInt32Array()
			for a in n:
				if comp[a] != c:
					continue
				var bi := nx[a] / 64
				var bj := ny[a] / 64
				for dj in range(-1, 2):
					for di in range(-1, 2):
						for b in bk.get((bj + dj) * 4096 + bi + di, []):
							if joined[comp[int(b)]] == 0:
								continue
							var dx := nx[int(b)] - nx[a]
							var dy := ny[int(b)] - ny[a]
							var d2 := dx * dx + dy * dy
							if d2 <= 64 * 64:
								pd.append(d2)
								pa.append(a)
								pb.append(int(b))
			var used := PackedByteArray()
			used.resize(pd.size())
			used.fill(0)
			for k in mini(pd.size(), 12):
				var bi2 := -1
				for q in pd.size():
					if used[q] != 0:
						continue
					if bi2 < 0 or pd[q] < pd[bi2] or (pd[q] == pd[bi2] and (pa[q] < pa[bi2] or (pa[q] == pa[bi2] and pb[q] < pb[bi2]))):
						bi2 = q
				used[bi2] = 1
				var a2: int = pa[bi2]
				var b2: int = pb[bi2]
				if _clear_fat(obs, ow, oh, nx[a2], ny[a2], nx[b2], ny[b2], -1):
					var w := FM.isqrt(int(pd[bi2]) * 64)
					(adj[a2] as Array).append([b2, w])
					(adj[b2] as Array).append([a2, w])
					joined[c] = 1
					progress = true
					break
		if not progress:
			break


## Turn a West town's own layout keys 180 degrees (_flip_all does the rest).
static func _w_flip(lay: Dictionary, w_m: int, h_m: int) -> void:
	for pr in lay.get("props", []):
		pr[1] = w_m - int(pr[1])
		pr[2] = h_m - int(pr[2])
		pr[3] = (int(pr[3]) + 512) & 1023
	for lw in lay.get("lowwalls", []):
		for q in 2:
			lw[q * 2] = w_m - int(lw[q * 2])
			lw[q * 2 + 1] = h_m - int(lw[q * 2 + 1])
	var fort: Dictionary = lay.get("fort", {})
	if not fort.is_empty():
		fort["x"] = w_m - int(fort["x"])
		fort["y"] = h_m - int(fort["y"])
		fort["dir"] = (int(fort["dir"]) + 512) & 1023
		for gp in fort.get("guns", []):
			gp[0] = w_m - int(gp[0])
			gp[1] = h_m - int(gp[1])
			gp[2] = (int(gp[2]) + 512) & 1023
	var sea: Dictionary = lay.get("sea", {})
	var piers: Array = sea.get("piers", [])
	for k in piers.size():
		var pq: PackedInt32Array = piers[k]
		for q in 4:
			pq[q * 2] = w_m - pq[q * 2]
			pq[q * 2 + 1] = h_m - pq[q * 2 + 1]
		piers[k] = pq
	lay["top"] = h_m - int(lay["top"])
	lay["bot"] = h_m - int(lay["bot"])
	var bm: PackedByteArray = lay.get("bmat", PackedByteArray())
	var nb := bm.size()
	for k in nb / 2:
		var t := bm[k]
		bm[k] = bm[nb - 1 - k]
		bm[nb - 1 - k] = t
	lay["bmat"] = bm


# ------------------------------------------ the shared town plan (phase C) --
# docs/DESIGN.md "The town plan (shared)". A campaign settlement battle's city
# carries the overworld town's plan (city "tp": campaign/ctown.gd
# battle_plan, decimetres in this canonical frame: the sea, or an inland
# town's back, up; the main street's far end, where the attackers come,
# down; the plaza at the origin), so the city fought in is the city on the
# map: the footprint is the open town's outline or the walls' trace, the
# plan's harbour shore the shoreline (refined by the seed's waves), its
# streets the street graph, its house slots the first houses (the lot
# filler does the rest), its landmarks real buildings (a fort with an inside
# on the 2c machinery, civic pieces as big stone blocks, the sea wall). The
# plan's shape is scaled to battle size by level (tp_scale): the plaza to
# the landward edge as deep as the generated maps (a West town 64 % of its
# band, a walled plan its radius), no wider than they are; landmark pieces
# keep their own size. Scenario keys and custom battles carry no plan and
# keep the generators above.

const B_PIECE := 18          # a landmark piece's solid body (drawn by the view from lay "pieces")
## The plan's piece names (the city dictionary carries integers only: a piece is its index here; the layout's
## "pieces" too), its town kinds and its landmark kinds (campaign/ctown.gd battle_plan).
const TP_NAMES: Array[String] = ["morro", "morro_sj", "fuerza", "san_felipe", "harbour_fort", "san_marcos", "alcazar",
	"ulua", "fort_charles", "rock_fort", "gallows", "tavern", "careened", "byrsa", "cothon", "euryalus", "acropolis",
	"greek_temple", "seawall", "baluarte", "bast_wall", "temple", "basilica", "chapel", "church", "cathedral",
	"twin_cathedral", "mansion", "capitol", "tower_rome", "itza_temple", "maya_pyramid", "fort", "shrine", "longhouse",
	"hut_big", "flagpole", "skull_rock"]
const TP_KINDS: Array[String] = ["town", "native", "maya", "haven", "roman"]
const TP_LKINDS: Array[String] = ["fort", "civic", "wall", "prop"]
const TP_TAG := -77777       # a shore array (coast_params' layout) followed by a table of the plan's shore
const TP_STEP := 4           # m between the shore table's samples
## Kit pieces' footprint (metres: width, depth) by plan piece name (game/battlekit_atlas2.gd FOOT, the battle kit's
## block 2, mirrored here for the rules: the sim cannot read the view's table).
const TP_FOOT := {"morro": [39, 42], "morro_sj": [37, 38], "fuerza": [24, 24], "san_felipe": [33, 34],
	"harbour_fort": [24, 25], "san_marcos": [38, 38], "alcazar": [27, 11], "ulua": [36, 39], "fort_charles": [29, 28],
	"rock_fort": [19, 18], "gallows": [5, 4], "tavern": [9, 7], "careened": [16, 17], "byrsa": [34, 37], "cothon": [32, 32],
	"euryalus": [36, 39], "acropolis": [34, 39], "greek_temple": [16, 11], "baluarte": [13, 10], "bast_wall": [6, 5],
	"temple": [12, 8], "basilica": [14, 8], "chapel": [6, 12], "church": [10, 19], "cathedral": [12, 20],
	"twin_cathedral": [14, 24], "mansion": [9, 6], "capitol": [19, 18], "tower_rome": [8, 8], "itza_temple": [21, 26],
	"maya_pyramid": [19, 21], "fort": [21, 21]}
## A civic or prop piece's body on the battle map at this share of the kit piece's size (per mille: the overworld
## pieces are miniatures, the kit's at their own true size; the owner: "the larger towers and buildings").
const TP_PIECE_PM := 1250
## A West plan town's plaza to its landward edge at most this per cent of the generated band's depth (W_D);
## its area this per cent of the band's; a walled plan's span at most this per cent of its radius.
const TP_WEST_DOWN := 66
const TP_WEST_AREA := 85
const TP_ROME_SPAN := 320
const TP_WEST_WIDE := 150

static var _tpg_key := ""
static var _tpg := {}


## The city's town plan (city "tp", campaign/ctown.gd battle_plan), {} without.
static func tp_of(p: Dictionary) -> Dictionary:
	var tp = p.get("tp", {})
	if tp is Dictionary and int((tp as Dictionary).get("v", 0)) == 1:
		return tp
	return {}


## A plan piece's name from its index (TP_NAMES), "" none.
static func tp_name(i: int) -> String:
	return TP_NAMES[i] if i >= 0 and i < TP_NAMES.size() else ""


## A plan piece's index (TP_NAMES), -1 none.
static func tp_index(pn: String) -> int:
	return TP_NAMES.find(pn)


## The kit piece's name for a plan piece ("lm_morro", "cv_cathedral": game/battlekit.gd block 2), "" none.
static func tp_kit_name(pn: String) -> String:
	if pn in ["morro", "morro_sj", "fuerza", "san_felipe", "harbour_fort", "san_marcos", "alcazar", "ulua",
			"fort_charles", "rock_fort", "gallows", "tavern", "careened", "byrsa", "cothon", "euryalus", "acropolis",
			"greek_temple", "baluarte", "bast_wall"]:
		return "lm_" + pn
	if TP_FOOT.has(pn):
		return "cv_" + pn
	return ""


## Scale of the plan on the battle map (battle metres per plan metre, per mille; m = dm x f / 10000): as much
## town as the generated maps (a West open town TP_WEST_AREA % of its band, a walled plan its disc), a West
## town's plaza to its landward edge at most TP_WEST_DOWN % of the band's depth and no wider than the band, a
## walled plan's span at most TP_ROME_SPAN % of its radius. A West town is drawn out along the shore (x) up to
## TP_WEST_WIDE % of its depth's scale for the rest of the area (the generated band is wide and shallow).
## Returns (x scale, y scale).
static func tp_scale(tp: Dictionary, level: int, west: bool, castrum: bool = false) -> Vector2i:
	var foot: Array = tp["foot"]
	var down := 1
	var x0 := 0
	var x1 := 0
	var y0 := 0
	var area := 0
	var n := foot.size() / 2
	for i in n:
		var x := int(foot[i * 2])
		var y := int(foot[i * 2 + 1])
		down = maxi(down, y)
		x0 = mini(x0, x)
		x1 = maxi(x1, x)
		y0 = mini(y0, y)
		area += x * int(foot[((i + 1) % n) * 2 + 1]) - int(foot[((i + 1) % n) * 2]) * y
	area = maxi(absi(area) / 2, 100)   # dm2
	var span := maxi(maxi(x1 - x0, down - y0), 1)
	var r: int = R_LEVEL[level]
	# (As much town as the generated maps: their area, m2.)
	# (A walled plan: the culture's own outline's area, the castrum's rectangle 2.4 r2, the others' disc.)
	var want_a: int = W_HW[level] * W_D[level] * 2 * TP_WEST_AREA / 100 if west else r * r * (240 if castrum else 314) / 100
	var f := FM.isqrt(want_a * 100 / area * 1000000)    # (10000 x sqrt(want / area): dm2 -> m2)
	if west:
		f = clampi(mini(f, W_D[level] * TP_WEST_DOWN / 100 * 10000 / down), 1500, 14000)
		# (Across the field up to TP_WEST_WIDE % of that, for the rest of the area, no wider than the band.)
		var fx := want_a * 100 / area * 1000000 / f
		fx = clampi(mini(fx, f * TP_WEST_WIDE / 100), f, maxi(W_HW[level] * 2 * 10000 / maxi(x1 - x0, 1), f))
		return Vector2i(fx, f)
	f = clampi(mini(f, r * TP_ROME_SPAN / 100 * 10000 / span), 1500, 14000)
	return Vector2i(f, f)


## The plan on the battle map, relative to the plaza (metres, this frame's axes), cached: f (tp_scale), foot
## (flat, the outline; a port's sea side on the shore), shore (flat, ordered along x; [] inland, moved seaward
## as far as the plaza and the quay need), x0 / x1 / up / down (the outline's extent: up and down positive),
## lines, lots ([x, y, size, hh, burn]), landmarks (the plan's, with "bx", "by" in metres), civic, high,
## gates.
static func tp_geom(p: Dictionary) -> Dictionary:
	var tp := tp_of(p)
	if tp.is_empty():
		return {}
	var west := is_west(p)
	var level: int = p["level"]
	var key := "%d|%d|%d|%d|%s" % [level, 1 if west else 0, int(p["walls"]), int(p.get("plan", PLAN_RING)), str(tp)]
	if key == _tpg_key:
		return _tpg
	var fv := tp_scale(tp, level, west, int(p.get("plan", PLAN_RING)) == PLAN_CASTRUM)
	var f := fv.y
	var fx := fv.x
	var sc := func(v: int) -> int:
		return v * f / 10000
	var scx := func(v: int) -> int:
		return v * fx / 10000
	var flat := func(a: Array) -> PackedInt32Array:
		var o := PackedInt32Array()
		for i in a.size():
			o.append(int(a[i]) * (fx if i % 2 == 0 else f) / 10000)
		return o
	var foot: PackedInt32Array = flat.call(tp["foot"])
	var shore: PackedInt32Array = flat.call(tp["shore"]) if int(tp.get("coast", 0)) != 0 else PackedInt32Array()
	var hs: int = W_PLAZA[level] if west else PLAZA_HS[level]
	if shore.size() >= 4:
		# The plaza and (a West town) the quay keep room from the water: the shore moved seaward where it is
		# nearer the plaza than that, the outline's sea side with it.
		var need: int = hs + (W_QUAY[level] + 10 if west else 16)
		var sy0 := _tp_shore_at(shore, 0)
		var shift := maxi(sy0 + need, 0)
		if shift > 0:
			var old := shore.duplicate()
			for i in range(1, shore.size(), 2):
				shore[i] -= shift
			for i in range(0, foot.size() - 1, 2):
				var x := foot[i]
				if foot[i + 1] < _tp_shore_at(old, x) + 12:
					foot[i + 1] = _tp_shore_at(shore, x) + 2
		for i in range(0, foot.size() - 1, 2):
			foot[i + 1] = maxi(foot[i + 1], _tp_shore_at(shore, foot[i]) + 2)
	var x0 := 0
	var x1 := 0
	var up := 0
	var down := 0
	for i in range(0, foot.size() - 1, 2):
		x0 = mini(x0, foot[i])
		x1 = maxi(x1, foot[i])
		up = maxi(up, -foot[i + 1])
		down = maxi(down, foot[i + 1])
	up = maxi(up, hs + 8)
	if shore.size() >= 4:
		for lm0 in tp["landmarks"]:
			if int((lm0 as Dictionary).get("off", 0)) != 0 and int(p["walls"]) >= 1:
				# (A fort out on the water: the sea above the shore deep enough for it and its causeway.)
				var fr0: int = (F_H[level] + F_B[level]) * 115 / 100
				up = maxi(up, -_tp_shore_at(shore, int((lm0 as Dictionary)["x"]) * fx / 10000) + 2 * fr0 + 40)
	var lines: Array = []
	for ln in tp["lines"]:
		lines.append(flat.call(ln))
	var ring: Array = []
	for ln2 in tp.get("ring", []):
		ring.append(flat.call(ln2))
	var lots: Array = []
	for lt in tp["lots"]:
		var la: Array = lt
		lots.append([scx.call(int(la[0])), sc.call(int(la[1])), int(la[2]), int(la[3]), int(la[4])])
	var lms: Array = []
	for lm in tp["landmarks"]:
		var d: Dictionary = (lm as Dictionary).duplicate()
		d["p"] = tp_name(int(d["p"]))
		d["kind"] = TP_LKINDS[clampi(int(d["kind"]), 0, TP_LKINDS.size() - 1)]
		d["bx"] = scx.call(int(d["x"]))
		d["by"] = sc.call(int(d["y"]))
		if d.has("line"):
			d["bline"] = flat.call(d["line"])
		lms.append(d)
	var cv: Dictionary = (tp["civic"] as Dictionary).duplicate()
	cv["p"] = tp_name(int(cv["p"]))
	cv["bx"] = scx.call(int(cv["x"]))
	cv["by"] = sc.call(int(cv["y"]))
	var hi: Array = tp["high"]
	var out := {"f": f, "fx": fx, "foot": foot, "shore": shore, "x0": x0, "x1": x1, "up": up, "down": down, "lines": lines,
		"ring": ring, "lots": lots, "landmarks": lms, "civic": cv, "high": [scx.call(int(hi[0])), sc.call(int(hi[1]))] if hi.size() == 2 else [],
		"gates": tp["gates"], "kind": TP_KINDS[clampi(int(tp["kind"]), 0, TP_KINDS.size() - 1)]}
	_tpg_key = key
	_tpg = out
	return out


## y of the plan's shore polyline (flat, relative metres) at x: the most landward crossing, else the nearer end's.
static func _tp_shore_at(sh: PackedInt32Array, x: int) -> int:
	var n := sh.size() / 2
	if n == 0:
		return -1000
	var best := -(1 << 30)
	for k in n - 1:
		var ax := sh[k * 2]
		var bx := sh[k * 2 + 2]
		if (x < mini(ax, bx)) or (x > maxi(ax, bx)):
			continue
		var ay := sh[k * 2 + 1]
		var by := sh[k * 2 + 3]
		var y := ay if ax == bx else ay + (by - ay) * (x - ax) / (bx - ax)
		best = maxi(best, y)
	if best > -(1 << 30):
		return best
	return sh[1] if absi(x - sh[0]) < absi(x - sh[n * 2 - 2]) else sh[n * 2 - 1]


## The shore of a plan town for shore_y (canonical, absolute metres, field w_m wide, town centre cx, cy): the
## coast_params layout (the seed's waves, the bend beyond) followed by TP_TAG, the table's first x, its step and
## the plan's shore every TP_STEP m (beyond its ends: on along the end's slope, at most 1 in 2).
static func tp_coast(p: Dictionary, g: Dictionary, w_m: int, cx: int, cy: int) -> PackedInt32Array:
	var sh: PackedInt32Array = g["shore"]
	var rng := _rng(int(p["seed"]) * 13 + 307)
	var n := sh.size() / 2
	var cp := PackedInt32Array([cy + _tp_shore_at(sh, 0), 0, cx, 0, _rr(rng, -200, 200), _rr(rng, 2, 4), _r(rng, 1024),
		_rr(rng, 1, 2), _r(rng, 1024), cy, TP_TAG, 0, TP_STEP])
	var xa := sh[0]
	var xb := sh[n * 2 - 2]
	var sa := 0
	var sb := 0
	if n >= 2:
		sa = clampi((sh[3] - sh[1]) * 1000 / maxi(sh[2] - sh[0], 1), -500, 500)
		sb = clampi((sh[n * 2 - 1] - sh[n * 2 - 3]) * 1000 / maxi(sh[n * 2 - 2] - sh[n * 2 - 4], 1), -500, 500)
	var x := 0
	while x <= w_m:
		var rx := x - cx
		var y := 0
		if rx < xa:
			y = sh[1] + sa * (rx - xa) / 1000
		elif rx > xb:
			y = sh[n * 2 - 1] + sb * (rx - xb) / 1000
		else:
			y = _tp_shore_at(sh, rx)
		cp.append(cy + mini(y, int(g["down"]) / 2))
		x += TP_STEP
	return cp


## The landmark that is the town's fort with an inside: a fort piece of the town's own table first (the Morro,
## San Felipe, the Ulua; not the governor's alcazar), else the generic harbour fort, else the generic city fort;
## of two of the same rank the one nearest the plaza (bx, by: metres from it; Portobelo's harbour forts, the
## one at the town's end of the harbour, not the headland's; docs/design/siege_and_towns.md "Portobelo and the
## fort's place"); -1 none.
static func tp_fort_pick(lms: Array) -> int:
	var best := -1
	var rank := 9
	var bd := 0
	for i in lms.size():
		var d: Dictionary = lms[i]
		if str(d["kind"]) != "fort" or str(d["p"]) == "alcazar":
			continue
		var rk := 0 if int(d.get("gen", 0)) == 0 and int(d.get("hf", 0)) != 2 else (1 if int(d.get("hf", 0)) == 2 else 2)
		var dx := int(d.get("bx", 0))
		var dy := int(d.get("by", 0))
		var dd := dx * dx + dy * dy
		if rk < rank or (rk == rank and dd < bd):
			rank = rk
			best = i
			bd = dd
	return best


## A plan landmark's kit footprint (metres, [w, d]).
static func tp_foot(pn: String) -> Array:
	return TP_FOOT.get(pn, [12, 12])


## The fort with an inside (slice 2c) for landmark lm of a plan town (outline o, canonical metres): the
## bastioned square sized by the piece (85-115 % of the generated fort), at the landmark's place clear of the
## plaza; on the shore with its seaward curtain on the water (a headland's), out on the water with its gate to
## the shore (an offshore rock's, a causeway built to it), or turned with its gate to the town (the high ground).
static func _tp_fort(o: Dictionary, lm: Dictionary, level: int, w_m: int) -> Dictionary:
	var pn := str(lm["p"])
	var ft := tp_foot(pn)
	var e := maxi(int(ft[0]), int(ft[1]))
	var kpm := clampi(e * 1000 / 36, 850, 1150)
	var fh: int = F_H[level] * kpm / 1000
	var fb: int = F_B[level] * kpm / 1000
	if FT.T.has(pn):
		return _tp_fort_tr(o, lm, level, w_m, pn, fh, fb)
	var rr := fh + fb
	var ext := rr + F_T / 2 + F_DITCH_GAP + F_DITCH + 4
	var px: int = o["px"]
	var py: int = o["py"]
	var hs: int = o["hs"]
	var coast := int(o["coast"]) != 0
	var off := coast and int(lm.get("off", 0)) != 0
	var fx: int = int(o["cx"]) + int(lm["bx"])
	var fy: int = int(o["cy"]) + int(lm["by"])
	var need := hs + rr * 142 / 100 + 14
	if not off:
		var dx := fx - px
		var dy := fy - py
		var l := FM.approx_len(dx, dy)
		if l < need:
			if l == 0:
				dy = 1
				l = 1
			fx = px + dx * need / l
			fy = py + dy * need / l
	fx = clampi(fx, ext + 8, w_m - ext - 8)
	var fdir := FM.atan2_a(fy - py, fx - px)
	var e_town := -1
	if coast:
		var cp: PackedInt32Array = o["cp"]
		var sy := shore_y(cp, fx)
		var tang := FM.atan2_a(shore_y(cp, fx + 20) - shore_y(cp, fx - 20), 40)
		if off:
			fdir = tang
			fy = maxi(sy - rr - 26, rr + 12)
			e_town = 9
		elif fy - sy < rr + 40:
			fdir = tang
			fy = sy + fh + 1
			if FM.approx_len(fx - px, fy - py) < need:
				fx = clampi(px + (need if fx >= px else -need), ext + 8, w_m - ext - 8)
				fy = shore_y(cp, fx) + fh + 1
	var fs := 1
	if e_town < 0:
		# (The plaza on the fort's local -x side: the main gate in the west curtain, fs 1.)
		var lx := (px - fx) * FM.cos_a(fdir) + (py - fy) * FM.sin_a(fdir)
		fs = 1 if lx < 0 else -1
	return {"x": fx, "y": fy, "h": fh, "b": fb, "dir": fdir, "side": fs, "level": level, "ext": ext, "piece": tp_index(pn),
		"off": 1 if off else 0, "e_town": e_town}


## A landmark fort's own trace (sim/fort_traces.gd: the outer line of its piece's rampart) scaled to the area
## of the 2c fort of half side fh and bastions fb: {"tr": vertices x, y (m, the piece frame: x right, y down,
## the front with the gate at -y; origin the piece's), "spm" the piece's scale per mille, "rr" its farthest
## vertex, "h" the nearest edge line from the parade's centre, "pc" that centre}.
static func tp_fort_shape(pn: String, fh: int, fb: int) -> Dictionary:
	var sq := fort_trace(fh, fb)
	var a2 := 0
	for k in sq.size():
		var p: Vector2i = sq[k]
		var q: Vector2i = sq[(k + 1) % sq.size()]
		a2 += p.x * q.y - q.x * p.y
	return tr_shape(pn, tr_spm_area(pn, absi(a2) / 2))


## A trace's scale (per mille) for the area a_m2 (m2).
static func tr_spm_area(pn: String, a_m2: int) -> int:
	return FM.isqrt(a_m2 * 1000000 / maxi(int((FT.T[pn] as Dictionary)["area"]), 1))


## The trace of plan piece pn (sim/fort_traces.gd) at scale spm per mille (tp_fort_shape's dictionary).
static func tr_shape(pn: String, spm: int) -> Dictionary:
	var t: Dictionary = FT.T[pn]
	var v: Array = t["v"]
	var twd: Array = t["tw"]
	var ttr := PackedInt32Array()
	var tw := PackedInt32Array()
	var rr := 0
	for q in v.size() / 2:
		var x := int(v[q * 2]) * spm / 10000
		var y := int(v[q * 2 + 1]) * spm / 10000
		ttr.append(x)
		ttr.append(y)
		tw.append(int(twd[q]) * spm / 10000)
	# A flank too short for a stretch of its own (shorter than 12 m: San Marcos's) is dropped, the face and
	# the curtain either side of it run on to meet (the walk then turns one corner there, not two).
	var sal: Array = (t["sal"] as Array).duplicate()
	var ang: Array = (t["ang"] as Array).duplicate()
	var tg := int(t["gate"])
	var again := true
	while again:
		again = false
		var n0 := ttr.size() / 2
		for k in n0:
			var k1 := (k + 1) % n0
			var ex := ttr[k1 * 2] - ttr[k * 2]
			var ey := ttr[k1 * 2 + 1] - ttr[k * 2 + 1]
			if ex * ex + ey * ey >= 144 or int(sal[k]) != 0 or int(sal[k1]) != 0 or k == tg or n0 <= 4:
				continue
			# (lines k-1 -> k and k1 -> k1 + 1, met at q)
			var kp := (k + n0 - 1) % n0
			var kn := (k1 + 1) % n0
			var ax := ttr[kp * 2]
			var ay := ttr[kp * 2 + 1]
			var ux := ttr[k * 2] - ax
			var uy := ttr[k * 2 + 1] - ay
			var bx := ttr[kn * 2]
			var by := ttr[kn * 2 + 1]
			var vx2 := ttr[k1 * 2] - bx
			var vy2 := ttr[k1 * 2 + 1] - by
			var den := ux * vy2 - uy * vx2
			if den == 0:
				continue
			var num := (bx - ax) * vy2 - (by - ay) * vx2
			var qx := ax + ux * num / den
			var qy := ay + uy * num / den
			var mx := (ttr[k * 2] + ttr[k1 * 2]) / 2
			var my := (ttr[k * 2 + 1] + ttr[k1 * 2 + 1]) / 2
			if (qx - mx) * (qx - mx) + (qy - my) * (qy - my) > 400:
				continue
			var d_in := FM.atan2_a(uy, ux)
			var d_out := FM.atan2_a(-vy2, -vx2)
			var turn := FM.angle_diff(d_in, d_out)   # (clockwise on the screen: a right turn is convex)
			ttr[k * 2] = qx
			ttr[k * 2 + 1] = qy
			ang[k] = 180 - turn * 360 / 1024
			ttr.remove_at(k1 * 2 + 1)
			ttr.remove_at(k1 * 2)
			sal.remove_at(k1)
			ang.remove_at(k1)
			tw.remove_at(k1)
			if k1 == 0:
				tg = n0 - 2 if tg == 0 else tg - 1
			elif tg > k:
				tg -= 1
			again = true
			break
	for q in ttr.size() / 2:
		rr = maxi(rr, FM.isqrt(ttr[q * 2] * ttr[q * 2] + ttr[q * 2 + 1] * ttr[q * 2 + 1]) + 1 + tw[q])
	var pcv: Array = t["pc"]
	var pcx := int(pcv[0]) * spm / 10000
	var pcy := int(pcv[1]) * spm / 10000
	var h := 1 << 20
	var n := ttr.size() / 2
	for k in n:
		var ax := ttr[k * 2]
		var ay := ttr[k * 2 + 1]
		var bx := ttr[((k + 1) % n) * 2]
		var by := ttr[((k + 1) % n) * 2 + 1]
		var l := maxi(FM.isqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay)), 1)
		h = mini(h, absi((bx - ax) * (pcy - ay) - (by - ay) * (pcx - ax)) / l)
	return {"tr": ttr, "tw": tw, "spm": spm, "rr": rr, "h": h, "pc": [pcx, pcy], "sal": sal, "ang": ang, "tg": tg}


## A trace fort's vertices on the map (fort-frame metres through _f_w): [vx, vy].
static func _tr_world(fort: Dictionary) -> Array:
	var ftr: PackedInt32Array = fort["tr"]
	var vx := PackedInt32Array()
	var vy := PackedInt32Array()
	for q in ftr.size() / 2:
		var w := _f_w(fort, ftr[q * 2], ftr[q * 2 + 1])
		vx.append(w.x)
		vy.append(w.y)
	return [vx, vy]


## How far seaward (the map's -y) of its origin a trace fort turned to `face` keeps its line: the line of the
## edge the seaward ray from the origin crosses first (the seaward curtain, or at a salient its face).
static func _tr_sea(shp: Dictionary, face: int) -> int:
	var probe := {"x": 0, "y": 0, "dir": (face + 256) & 1023, "tr": shp["tr"]}
	var w := _tr_world(probe)
	var vx: PackedInt32Array = w[0]
	var vy: PackedInt32Array = w[1]
	var n := vx.size()
	var best := -(1 << 20)
	var dist := int(shp["h"])
	for k in n:
		var ax := vx[k]
		var ay := vy[k]
		var bx := vx[(k + 1) % n]
		var by := vy[(k + 1) % n]
		if (ax < 0) == (bx < 0) and ax != 0 and bx != 0:
			continue
		var y := ay if ax == bx else ay + (by - ay) * (0 - ax) / (bx - ax)
		if y >= 0 or y <= best:
			continue
		best = y
		var l := maxi(FM.isqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay)), 1)
		dist = absi(ax * by - ay * bx) / l
	return dist


## The fort with an inside (slice 2c) on its own piece's trace (_tp_fort for a piece with one): the trace
## scaled to the 2c fort's area, at the landmark's place clear of the plaza, turned with its gate (the
## piece's front) to the plaza; on the shore with the line its seaward ray crosses on the waterline; out on
## the water with its gate to the shore (the causeway's).
static func _tp_fort_tr(o: Dictionary, lm: Dictionary, level: int, w_m: int, pn: String, fh: int, fb: int) -> Dictionary:
	var shp := tp_fort_shape(pn, fh, fb)
	var rr: int = shp["rr"]
	var ext := rr + F_T / 2 + F_DITCH_GAP + F_DITCH + 4
	var px: int = o["px"]
	var py: int = o["py"]
	var hs: int = o["hs"]
	var coast := int(o["coast"]) != 0
	var off := coast and int(lm.get("off", 0)) != 0
	var fx: int = int(o["cx"]) + int(lm["bx"])
	var fy: int = int(o["cy"]) + int(lm["by"])
	var need := hs + rr + 14
	if not off:
		var dx := fx - px
		var dy := fy - py
		var l := FM.approx_len(dx, dy)
		if l < need:
			if l == 0:
				dy = 1
				l = 1
			fx = px + dx * need / l
			fy = py + dy * need / l
	fx = clampi(fx, ext + 8, w_m - ext - 8)
	var face := FM.atan2_a(py - fy, px - fx)
	if coast:
		var cp: PackedInt32Array = o["cp"]
		var sy := shore_y(cp, fx)
		var tang := FM.atan2_a(shore_y(cp, fx + 20) - shore_y(cp, fx - 20), 40)
		if off:
			face = (tang + 256) & 1023
			fy = maxi(sy - rr - 26, rr + 12)
		elif fy - sy < rr + 40:
			# (On the shore: its seaward line on the waterline, its gate still to the plaza.)
			for it in 2:
				face = FM.atan2_a(py - (sy + rr / 2), px - fx)
				var ds := _tr_sea(shp, face)
				fy = sy + ds + 1
				if it == 0 and FM.approx_len(fx - px, fy - py) < need:
					fx = clampi(px + (need if fx >= px else -need), ext + 8, w_m - ext - 8)
					sy = shore_y(cp, fx)
				elif it == 0:
					break
			# (Not off the map's top: its seaward point at least 4 m in.)
			var pw := _tr_world({"x": 0, "y": 0, "dir": (face + 256) & 1023, "tr": shp["tr"]})
			var pwy: PackedInt32Array = pw[1]
			var twl: PackedInt32Array = shp["tw"]
			var top := 0
			for q in pwy.size():
				top = mini(top, pwy[q] - twl[q])
			fy = maxi(fy, -top + 4)
	var h: int = shp["h"]
	return {"x": fx, "y": fy, "h": h, "b": rr - h, "dir": (face + 256) & 1023, "face": face, "side": 1, "level": level,
		"ext": ext, "piece": tp_index(pn), "off": 1 if off else 0, "e_town": -1, "tr": shp["tr"], "spm": shp["spm"],
		"rr": rr, "pc": shp["pc"], "sal": shp["sal"], "ang": shp["ang"], "tg": shp["tg"], "tw": shp["tw"]}


## West open town, plan mode (west_outline): the plaza at the frame's centre, the plan's outline (its landward
## and top sides per metre for _w_bot / _w_top), the plan's shore, the fort with an inside, the landmarks.
static func _w_outline_tp(p: Dictionary, w_m: int, o: Dictionary) -> void:
	var g := tp_geom(p)
	var level: int = p["level"]
	var walls: int = p["walls"]
	var cx := (w_m / 2) & ~1
	var cy := W_TOP + int(g["up"])
	o["cx"] = cx
	o["cy"] = cy
	o["px"] = cx
	o["py"] = cy
	o["top"] = cy - int(g["up"])
	o["bot"] = cy + int(g["down"])
	o["dep"] = int(g["up"]) + int(g["down"])
	o["r0"] = int(o["dep"]) / 2
	o["hw"] = maxi(-int(g["x0"]), int(g["x1"]))
	o["x0"] = cx + int(g["x0"])
	o["x1"] = cx + int(g["x1"])
	o["tp"] = 1
	var coast := int(o["coast"]) != 0
	# (A port whose plan has no shore, Port of Spain: keeps west_outline's generated coast, as the ring path does.)
	if coast and (g["shore"] as PackedInt32Array).size() >= 4:
		o["cp"] = tp_coast(p, g, w_m, cx, cy)
	var foot: PackedInt32Array = g["foot"]
	var vx := PackedInt32Array()
	var vy := PackedInt32Array()
	for i in range(0, foot.size() - 1, 2):
		var x := cx + foot[i]
		var y := cy + foot[i + 1]
		if coast:
			y = maxi(y, shore_y(o["cp"], x) + 2)
		vx.append(x)
		vy.append(y)
	o["vx"] = vx
	o["vy"] = vy
	# The outline's landward (largest y) and top (smallest y) side at every metre.
	var tb := PackedInt32Array()
	tb.resize(w_m + 1)
	tb.fill(-1)
	var tt := PackedInt32Array()
	tt.resize(w_m + 1)
	tt.fill(1 << 20)
	var nv := vx.size()
	for k in nv:
		var ax := vx[k]
		var ay := vy[k]
		var bx := vx[(k + 1) % nv]
		var by := vy[(k + 1) % nv]
		for x in range(clampi(mini(ax, bx), 0, w_m), clampi(maxi(ax, bx), 0, w_m) + 1):
			var y := ay if ax == bx else ay + (by - ay) * (x - ax) / (bx - ax)
			tb[x] = maxi(tb[x], y)
			tt[x] = mini(tt[x], y)
	for x in w_m + 1:
		if tb[x] < 0:
			tb[x] = int(o["bot"])
		if tt[x] >= (1 << 20):
			tt[x] = int(o["top"])
	o["tp_bot"] = tb
	o["tp_top"] = tt
	# The fort with an inside (walls 1-2): the plan's landmark fort, else a generic one on the high ground (or
	# where the generated maps put it).
	o["fort"] = {}
	var lms: Array = g["landmarks"]
	o["tp_fort_i"] = -1
	if walls >= 1:
		var fi := tp_fort_pick(lms)
		var lm: Dictionary = {}
		if fi >= 0:
			lm = lms[fi]
			o["tp_fort_i"] = fi
		else:
			var hi: Array = g["high"]
			var fhh: int = F_H[level] + F_B[level]
			var hx: int = int(hi[0]) if hi.size() == 2 else (int(g["x1"]) - fhh - 10 if int(p["seed"]) % 2 == 0 else int(g["x0"]) + fhh + 10)
			var hy: int = int(hi[1]) if hi.size() == 2 else -int(g["up"]) + fhh
			lm = {"p": "harbour_fort" if coast else "fort", "bx": hx, "by": hy, "off": 0}
		o["fort"] = _tp_fort(o, lm, level, w_m)
		_tp_fort_overwatch(o, g, fi, level, w_m)


## The fort overwatches the plaza (docs/design/siege_and_towns.md "The fort overwatches the plaza (as built,
## 2026-11-05)"; walls 1-2, the open town round its fort): the walled fort is the one whose walk stands within
## OVW_REACH of the plaza's centre (musketeers on it reach the plaza at fire at will). Of the plan's fort
## landmarks that do, the first by tp_fort_pick's order (the town's own, the generic harbour fort, the generic
## city fort; the nearest of a rank); none does: a fort of its own by the plaza (_tp_ovw_site), the generic
## landmark it replaces not drawn, a named one (the Morro, San Felipe, the Ulua...) left standing as scenery; no
## site fits: the old pick, as before. Sets o["fort"], o["tp_fort_i"] and, for a fort it moved, o["glacis"] (1:
## the open ground from the fort's ditch to the plaza is kept clear of houses, _tp_glacis).
static func _tp_fort_overwatch(o: Dictionary, g: Dictionary, fi: int, level: int, w_m: int) -> void:
	var lms: Array = g["landmarks"]
	if _tp_ovw_d(o, o["fort"]) <= OVW_REACH:
		return  # (the old pick overwatches: kept, its town as before)
	o["glacis"] = 1
	for i in _tp_fort_order(lms):
		if i == fi:
			continue
		var f := _tp_fort(o, lms[i], level, w_m)
		if _tp_ovw_d(o, f) <= OVW_REACH:
			o["fort"] = f
			o["tp_fort_i"] = i
			return
	var rep := -1
	if fi >= 0:
		var d0: Dictionary = lms[fi]
		if int(d0.get("gen", 0)) != 0 or int(d0.get("hf", 0)) == 2:
			rep = fi  # (a generic fort: it moves; a named one stays as scenery)
	var site := _tp_ovw_site(o, g, rep, level, w_m)
	if site.is_empty():
		o["glacis"] = 0
		return
	o["fort"] = site[0]
	o["tp_fort_i"] = rep if int(site[1]) < 0 else int(site[1])


## The plan's fort landmarks in tp_fort_pick's order (rank, then metres from the plaza, then table order).
static func _tp_fort_order(lms: Array) -> Array:
	var out: Array = []
	var keys: Array = []
	for i in lms.size():
		var d: Dictionary = lms[i]
		if str(d["kind"]) != "fort" or str(d["p"]) == "alcazar":
			continue
		var rk := 0 if int(d.get("gen", 0)) == 0 and int(d.get("hf", 0)) != 2 else (1 if int(d.get("hf", 0)) == 2 else 2)
		var dx := int(d.get("bx", 0))
		var dy := int(d.get("by", 0))
		var key := rk * (1 << 24) + mini(dx * dx + dy * dy, (1 << 24) - 1)
		var at := 0
		while at < keys.size() and int(keys[at]) <= key:
			at += 1
		keys.insert(at, key)
		out.insert(at, i)
	return out


## Metres from the plaza's centre to the nearest point of the fort's walk (its trace's outer line plus the
## parapet and half the walk: the walkway's centre line, where the men stand); 1 << 20 for no fort.
static func _tp_ovw_d(o: Dictionary, f: Dictionary) -> int:
	if f.is_empty() or not f.has("tr"):
		return 1 << 20
	var tw := _tr_world(f)
	var vx: PackedInt32Array = tw[0]
	var vy: PackedInt32Array = tw[1]
	var px: int = o["px"]
	var py: int = o["py"]
	var best := 1 << 30
	var n := vx.size()
	for k in n:
		var dcm := _seg_dist_cm(px * 100, py * 100, vx[k] * 100, vy[k] * 100, vx[(k + 1) % n] * 100, vy[(k + 1) % n] * 100)
		best = mini(best, dcm)
	return best / 100 + F_PP + WALK_W / 2


## A fort of its own by the plaza (_tp_fort_overwatch): the generic piece (the harbour fort in a port, the city
## fort inland) tried at each bearing from the plaza in turn, as near as _tp_fort's clearance from the plaza
## allows, then moved along its bearing so its walk stands OVW_AT from the plaza's centre. A port: on the side of
## the plan's old fort first, along the shore (the quay's end: the fort on the waterline, its landward curtain to
## the plaza), then turning landward in 22.5 degree steps, then the other side the same, then straight landward;
## inland: behind the plaza (away from the attackers' road), then beside it, then before it. A site is taken when its walk is within OVW_REACH, it stands on the map and
## inside the town's landward edge, its ditch keeps OVW_LM_GAP off the plan's other landmarks (`rep`, the one it
## replaces, and the generic forts' bodies aside) and the church, and the church is not on its glacis; a site on
## one of the town's own forts (Portobelo's at the town's end) takes its place: that fort stands there (its body
## not drawn at its own spot). [fort, the landmark it takes or -1]; [] when none fits.
static func _tp_ovw_site(o: Dictionary, g: Dictionary, rep: int, level: int, w_m: int) -> Array:
	var coast := int(o["coast"]) != 0
	var pn := "harbour_fort" if coast else "fort"
	var lms: Array = g["landmarks"]
	var px: int = o["px"]
	var py: int = o["py"]
	var cx: int = o["cx"]
	var cy: int = o["cy"]
	var angs: Array = []
	if coast:
		var east := true
		if rep >= 0:
			east = int((lms[rep] as Dictionary)["bx"]) >= px - cx
		else:
			var fo: Dictionary = o["fort"]
			east = fo.is_empty() or int(fo["x"]) >= px
		angs = [0, 64, 128, 192, 512, 448, 384, 320, 256] if east else [512, 448, 384, 320, 0, 64, 128, 192, 256]
	else:
		angs = [768, 704, 832, 640, 896, 0, 512, 128, 384, 256]
	# (The obstacles: the other landmarks' bodies (drawn at TP_PIECE_PM) and the church, [x, y, radius m, the
	# landmark if it is one of the town's own forts else -1].)
	var obst: Array = []
	for i in lms.size():
		var d: Dictionary = lms[i]
		if i == rep or str(d["kind"]) == "wall":
			continue
		var own_f := -1
		if str(d["kind"]) == "fort" and str(d["p"]) != "alcazar":
			if int(d.get("gen", 0)) != 0 or int(d.get("hf", 0)) == 2:
				continue  # (a generic fort's body (the level-2 town's on its high ground) is scenery: not placed where the fort stands)
			own_f = i
		var ft := tp_foot(str(d["p"]))
		obst.append([cx + int(d["bx"]), cy + int(d["by"]), maxi(int(ft[0]), int(ft[1])) * TP_PIECE_PM / 2000, own_f])
	var cv: Dictionary = g["civic"]
	var cft := tp_foot(str(cv["p"]))
	var ch := [cx + int(cv["bx"]), cy + int(cv["by"]), maxi(int(cft[0]), int(cft[1])) * TP_PIECE_PM / 2000, -1]
	obst.append(ch)
	for a in angs:
		var ux := FM.cos_a(int(a))
		var uy := FM.sin_a(int(a))
		var f: Dictionary = {}
		var dist := 8
		for it in 3:
			# (First as near as the clearance allows (_tp_fort pushes it out from 8 m), then along the bearing by
			# the walk's miss of OVW_AT: on the shore _tp_fort sets it on the waterline, so its walk moves too.)
			var lm := {"p": pn, "bx": px - cx + ux * dist / FM.TRIG_ONE, "by": py - cy + uy * dist / FM.TRIG_ONE, "off": 0}
			f = _tp_fort(o, lm, level, w_m)
			var wd := _tp_ovw_d(o, f)
			if absi(wd - OVW_AT) <= 4:
				break
			dist = maxi(FM.approx_len(int(f["x"]) - px, int(f["y"]) - py) + OVW_AT - wd, 8)
		if _tp_ovw_d(o, f) > OVW_REACH:
			continue
		var fx := int(f["x"])
		var fy := int(f["y"])
		# (On the map and inside the town's landward edge: its walls and towers, and its ditch landward.)
		var tw := _tr_world(f)
		var twy: PackedInt32Array = tw[1]
		var twr: PackedInt32Array = f["tw"]
		var y0 := 1 << 20
		var y1 := -(1 << 20)
		for q in twy.size():
			y0 = mini(y0, twy[q] - twr[q])
			y1 = maxi(y1, twy[q] + twr[q])
		if y0 < 2 or y1 + F_T / 2 + F_DITCH_GAP + F_DITCH > int(o["bot"]):
			continue
		var ok := true
		var take := -1
		for ob in obst:
			if _tp_fort_gap(f, int(ob[0]), int(ob[1])) < int(ob[2]) + F_DITCH_GAP + F_DITCH + OVW_LM_GAP:
				if int(ob[3]) >= 0 and take < 0:
					take = int(ob[3])  # (on one of the town's own forts: it stands here instead)
					continue
				ok = false
				break
		if ok and _seg_dist_cm(int(ch[0]) * 100, int(ch[1]) * 100, px * 100, py * 100, fx * 100, fy * 100) \
				< (GLACIS_HW + int(ch[2])) * 100:
			ok = false  # (the church on the glacis)
		if ok:
			return [f, take]
	return []


## Metres from (x, y) to a trace fort's outer line or its corner towers' rims; -1 inside the line.
static func _tp_fort_gap(f: Dictionary, x: int, y: int) -> int:
	var tw := _tr_world(f)
	var vx: PackedInt32Array = tw[0]
	var vy: PackedInt32Array = tw[1]
	var twr: PackedInt32Array = f["tw"]
	var n := vx.size()
	var best := 1 << 30
	var inside := false
	for k in n:
		var k1 := (k + 1) % n
		best = mini(best, _seg_dist_cm(x * 100, y * 100, vx[k] * 100, vy[k] * 100, vx[k1] * 100, vy[k1] * 100) / 100)
		best = mini(best, maxi(FM.approx_len(vx[k] - x, vy[k] - y) - twr[k], 0))
		if (vy[k] > y) != (vy[k1] > y) and x < vx[k] + (vx[k1] - vx[k]) * (y - vy[k]) / (vy[k1] - vy[k]):
			inside = not inside
	return -1 if inside else best


## The fort's glacis (_tp_fort_overwatch): open ground from beyond the fort's ditch toward the plaza, GLACIS_HW
## either side of the line between them, kept (no houses, landmarks, trees or outcrops: the walk's line of fire
## to the plaza clear of roofs; roads may cross it). wc["glacis"] = [x0, y0, x1, y1] (m), the kept line.
static func _tp_glacis(wc: Dictionary, fort: Dictionary) -> void:
	var o: Dictionary = wc["o"]
	var px: int = o["px"]
	var py: int = o["py"]
	var fx := int(fort["x"])
	var fy := int(fort["y"])
	var l := maxi(FM.approx_len(fx - px, fy - py), 1)
	var a := maxi(_tp_ovw_d(o, fort) - F_PP - WALK_W / 2 - F_DITCH_GAP - F_DITCH - 2, 0)
	var sx := px + (fx - px) * a / l
	var sy := py + (fy - py) * a / l
	_keep_seg(wc["keep"], wc["ow"], wc["oh"], sx, sy, px, py, GLACIS_HW)
	wc["glacis"] = PackedInt32Array([sx, sy, px, py])


## A landmark's solid body (a West plan town): a quad w x d m centred at (x, y) with its front toward `face`,
## its cells (within 0.6 m of the outline) open ground (or the sea, `wet`) off the roads and the blocked ground;
## a building record (kind kd, height hd dm, material; entry 17 = 1: drawn by the view as the piece) and the
## view's piece [kit name, x, y, face, scale per mille, radius m]. Returns false where it does not fit.
static func _tp_block(wc: Dictionary, pn: String, x: int, y: int, face: int, w: int, d: int, kd: int, hd: int,
		mat: int, wet: bool, scale_pm: int) -> bool:
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var obs: PackedByteArray = wc["obs"]
	var keep: PackedByteArray = wc["keep"]
	var blk: PackedByteArray = wc["blk"]
	var own: PackedInt32Array = wc["own"]
	var fx := FM.cos_a(face)
	var fy := FM.sin_a(face)
	# (u along the front, n from the front into the body: corners front-left, front-right, back-right, back-left.)
	var nx := -fx
	var ny := -fy
	var ux := -ny
	var uy := nx
	var ax := x * 100 - ux * w * 50 / FM.TRIG_ONE - nx * d * 50 / FM.TRIG_ONE
	var ay := y * 100 - uy * w * 50 / FM.TRIG_ONE - ny * d * 50 / FM.TRIG_ONE
	var body := _w_quad(ax, ay, ux, uy, nx, ny, w, d, 0, 0)
	var cells: PackedInt32Array = (_w_cells(_w_grow(body, ux, uy, nx, ny, 60), ow, oh) as Array)[2]
	if cells.size() < 4:
		return false
	for c in cells:
		var k := obs[c]
		if keep[c] != 0 or own[c] != 0 or not (k == C_OPEN or (wet and k == C_WATER)) or (blk[c] != 0 and k != C_WATER):
			return false
	var blds: Array = wc["buildings"]
	var idx := blds.size()
	for c in cells:
		obs[c] = C_BUILDING
		own[c] = idx + 1
		blk[c] = 1
	var xs := PackedInt32Array()
	var ys := PackedInt32Array()
	for k2 in 4:
		xs.append((body[k2 * 2] + 50) / 100)
		ys.append((body[k2 * 2 + 1] + 50) / 100)
	blds.append([mini(mini(xs[0], xs[1]), mini(xs[2], xs[3])), mini(mini(ys[0], ys[1]), mini(ys[2], ys[3])),
		maxi(maxi(xs[0], xs[1]), maxi(xs[2], xs[3])), maxi(maxi(ys[0], ys[1]), maxi(ys[2], ys[3])),
		kd, W_STYLE, SH_QUAD, xs[0], ys[0], xs[1], ys[1], xs[2], ys[2], xs[3], ys[3], hd, mat, 1])
	(wc["pieces"] as Array).append([tp_index(pn), x, y, face, scale_pm, maxi(w, d) / 2, 0])
	return true


## A landmark body tried at (x, y), then nudged up to 5 times 6 m away from the plaza.
static func _tp_block_near(wc: Dictionary, pn: String, x: int, y: int, face: int, w: int, d: int, kd: int, hd: int,
		mat: int, wet: bool, scale_pm: int) -> bool:
	var o: Dictionary = wc["o"]
	var dx := x - int(o["px"])
	var dy := y - int(o["py"])
	var l := maxi(FM.approx_len(dx, dy), 1)
	for k in 6:
		var qx := x + dx * 6 * k / l
		var qy := y + dy * 6 * k / l
		if _tp_block(wc, pn, qx, qy, face, w, d, kd, hd, mat, wet, scale_pm):
			return true
	return false


## The plan's landmarks in a West town (_city_west, plan mode, after the fort): the inside fort's piece and,
## out on the water, its causeway; the other landmarks as solid stone (a second fort, civic pieces, the
## taverns, the gallows, a careened hull) at their places; the sea wall along the shore. Returns the roads it
## made ([points, width, kind]: the causeway).
static func _tp_west_marks(wc: Dictionary, p: Dictionary) -> Array:
	var o: Dictionary = wc["o"]
	var g := tp_geom(p)
	var obs: PackedByteArray = wc["obs"]
	var keep: PackedByteArray = wc["keep"]
	var blk: PackedByteArray = wc["blk"]
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var cx: int = o["cx"]
	var cy: int = o["cy"]
	var coast := int(o["coast"]) != 0
	var cp: PackedInt32Array = o["cp"]
	var roads: Array = []
	var fort: Dictionary = o["fort"]
	var fw: Dictionary = wc.get("fort_w", {})
	if not fort.is_empty() and not fw.is_empty():
		var g0: Dictionary = (fw["gates"] as Array)[0]
		var ft := tp_foot(tp_name(int(fort["piece"])))
		var rr := int(fort["h"]) + int(fort["b"])
		var spm := 2 * rr * 950 / maxi(maxi(int(ft[0]), int(ft[1])), 1)
		var pface := int(g0["dir"])
		if fort.has("tr"):
			# (Its own trace: the piece drawn at the trace's scale and turn, the walls on its rampart.)
			spm = int(fort["spm"])
			pface = int(fort["face"])
		(wc["pieces"] as Array).append([int(fort["piece"]), int(fort["x"]), int(fort["y"]), pface, spm, rr, 1])
		if int(fort.get("off", 0)) != 0 and coast:
			# The causeway: from the gate's outside to the shore, 8 m wide, open ground.
			var gx := int(g0["ox"])
			var gy := int(g0["oy"])
			var ey := shore_y(cp, gx) + 6
			_keep_seg(keep, ow, oh, gx, gy, gx, ey, CAUSEWAY_HW + 1)
			for j in range(maxi((gy - 4) / 2, 0), mini((ey + 4) / 2 + 1, oh)):
				for i in range(maxi((gx - CAUSEWAY_HW - 1) / 2, 0), mini((gx + CAUSEWAY_HW + 1) / 2 + 1, ow)):
					var c := j * ow + i
					if obs[c] == C_WATER:
						obs[c] = C_OPEN
						blk[c] = 0
			roads.append([PackedInt32Array([gx, gy, gx, ey]), 2 * CAUSEWAY_HW, 2])
	var fi: int = o.get("tp_fort_i", -1)
	var lms: Array = g["landmarks"]
	for i in lms.size():
		if i == fi:
			continue
		var d: Dictionary = lms[i]
		var pn := str(d["p"])
		var x := cx + int(d["bx"])
		var y := cy + int(d["by"])
		var kd2 := str(d["kind"])
		if kd2 == "wall":
			if coast:
				_tp_sea_wall(wc, d)
			continue
		if tp_kit_name(pn) == "":
			continue
		var ft2 := tp_foot(pn)
		var w := maxi(int(ft2[0]) * TP_PIECE_PM / 1000, 3)
		var dd := maxi(int(ft2[1]) * TP_PIECE_PM / 1000, 3)
		var face := int(d["face"])
		var kd := B_PIECE
		var hd := 90
		var mat := MAT_STONE
		match pn:
			"tavern":
				kd = B_TAVERN
				hd = 60
			"gallows":
				hd = 30
				mat = MAT_TIMBER
			"careened":
				hd = 40
				mat = MAT_TIMBER
			"alcazar":
				kd = B_GOVERNOR
				hd = 80
		if kd2 == "fort":
			kd = B_FORT
			hd = 110
		var wet := false
		if coast:
			var sy := shore_y(cp, x)
			if int(d.get("off", 0)) != 0:
				wet = true
			elif y - sy < dd / 2 + 6:
				y = sy + dd / 2 + 4
		_tp_block_near(wc, pn, x, y, face, w, dd, kd, hd, mat, wet, TP_PIECE_PM)
	return roads


## The sea wall (Cartagena's: a wall run along the harbour shore with a baluarte every fourth piece, a gap at
## the quay's middle): stone 2 m thick on the waterline, where the plan's line runs; the view's pieces along it.
static func _tp_sea_wall(wc: Dictionary, d: Dictionary) -> void:
	var o: Dictionary = wc["o"]
	var cp: PackedInt32Array = o["cp"]
	var obs: PackedByteArray = wc["obs"]
	var own: PackedInt32Array = wc["own"]
	var blk: PackedByteArray = wc["blk"]
	var ow: int = wc["ow"]
	var oh: int = wc["oh"]
	var ln: PackedInt32Array = d.get("bline", PackedInt32Array())
	if ln.size() < 4:
		return
	var cx: int = o["cx"]
	var xa := cx + ln[0]
	var xb := cx + ln[ln.size() - 2]
	var gap0 := int(o["px"]) - 24
	var gap1 := int(o["px"]) + 24
	var blds: Array = wc["buildings"]
	var x := mini(xa, xb)
	var q := 0
	while x < maxi(xa, xb):
		var x2 := x + 8
		if x2 > gap0 and x < gap1:
			x = gap1
			continue
		var ya := shore_y(cp, x) + 1
		var yb := shore_y(cp, x2) + 1
		var idx := blds.size()
		var n_ok := 0
		for i in range(maxi(x / 2, 0), mini(x2 / 2, ow)):
			var yy := ya + (yb - ya) * (i * 2 - x) / 8
			for j in range(maxi(yy / 2 - 1, 0), mini(yy / 2 + 1, oh)):
				var c := j * ow + i
				if obs[c] == C_OPEN or obs[c] == C_WATER:
					obs[c] = C_BUILDING
					own[c] = idx + 1
					blk[c] = 1
					n_ok += 1
		if n_ok > 0:
			var ang := FM.atan2_a(yb - ya, 8)
			blds.append([x, mini(ya, yb) - 1, x2, maxi(ya, yb) + 1, B_PIECE, W_STYLE, SH_QUAD, x, ya - 1, x2, yb - 1, x2, yb + 1,
				x, ya + 1, 60, MAT_STONE, 1])
			var pn := "baluarte" if q % 4 == 1 else "bast_wall"
			(wc["pieces"] as Array).append([tp_index(pn), (x + x2) / 2, (ya + yb) / 2, (ang + 768) & 1023,
				1400 if pn == "bast_wall" else 1000, 4, 0])
		q += 1
		x = x2


## A plan street's waypoints on the map (absolute): its points; an end within 16 m of the landward edge (or
## beyond) carried on to 22 m beyond it (a street mouth); an end on the waterfront kept on the land.
static func _tp_way(o: Dictionary, line: PackedInt32Array, w_m: int) -> PackedInt32Array:
	var cx: int = o["cx"]
	var cy: int = o["cy"]
	var coast := int(o["coast"]) != 0
	var way := PackedInt32Array()
	for i in range(0, line.size() - 1, 2):
		var x := clampi(cx + line[i], 6, w_m - 6)
		var y := cy + line[i + 1]
		if coast:
			y = maxi(y, shore_y(o["cp"], x) + 8)
		if way.size() >= 2 and absi(way[way.size() - 2] - x) + absi(way[way.size() - 1] - y) < 6:
			continue
		way.append(x)
		way.append(y)
	if way.size() < 4:
		return way
	for e in 2:
		var k := 0 if e == 0 else way.size() - 2
		var x2 := way[k]
		var y2 := way[k + 1]
		var bot := _w_bot(o, x2)
		if y2 >= bot - 16:
			if e == 0:
				var w2 := PackedInt32Array([x2, bot + 22])
				w2.append_array(way)
				way = w2
			else:
				way.append(x2)
				way.append(bot + 22)
	return way


## The town's main street from the plan (its first line), as the high street's waypoints.
static func _tp_main_way(o: Dictionary, p: Dictionary, w_m: int) -> PackedInt32Array:
	var lines: Array = tp_geom(p)["lines"]
	if lines.is_empty():
		return PackedInt32Array([int(o["px"]), int(o["py"]), int(o["px"]), _w_bot(o, int(o["px"])) + 22])
	return _tp_way(o, lines[0], w_m)


## The plan's other streets (cross streets: roads kind 2, traced round what stands) and the extra roads; their
## ends beyond the landward edge are street mouths.
static func _tp_west_streets(wc: Dictionary, p: Dictionary, extra: Array, roads: Array, crosses: Array, mouths: Array,
		level: int) -> void:
	var o: Dictionary = wc["o"]
	var lines: Array = tp_geom(p)["lines"]
	var w_m: int = int(wc["ow"]) * 2
	var order: Array = []
	for k in range(1, lines.size()):
		var ln: PackedInt32Array = lines[k]
		var sx := 0
		for i in range(0, ln.size() - 1, 2):
			sx += ln[i]
		order.append([sx / maxi(ln.size() / 2, 1), k])
	order.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for ok in order:
		var way := _tp_way(o, lines[int(ok[1])], w_m)
		if way.size() < 4:
			continue
		var cw := 8 if level > 0 else 7
		var pts := _w_road(wc, way, cw / 2, 1, 12)
		if pts.size() < 6:
			continue
		roads.append([pts, cw, 2])
		crosses.append(pts)
		_tp_mouth(o, pts, mouths)
	for rl in tp_geom(p)["ring"]:
		var way2 := _tp_way(o, rl, w_m)
		if way2.size() < 4:
			continue
		var pts2 := _w_road(wc, way2, 3, 1, 8)
		if pts2.size() >= 6:
			roads.append([pts2, 7, 2])
			_tp_mouth(o, pts2, mouths)
	for r in extra:
		roads.append(r)


## A plan town's stake palisade (walls 2; balance pass on plan maps): 9 m outside the outline's landward side
## from one end of the town to the other, up its flanks as well (a 4-connected line of 2 m cells: where the
## edge rises it climbs the column), gaps where the roads, buildings and the sea are.
static func _tp_palisade(wc: Dictionary, o: Dictionary, keep: PackedByteArray, blk: PackedByteArray, obs: PackedByteArray,
		ow: int, oh: int) -> void:
	var path: Array = []
	var prow := -1
	for ic in range(maxi(int(o["x0"]) / 2, 1), mini(int(o["x1"]) / 2 + 1, ow - 1)):
		var row := (_w_bot(o, ic * 2 + 1) + 9) / 2
		if prow >= 0 and absi(row - prow) > 1:
			var st := 1 if row > prow else -1
			# (The climb in the column nearer the town's middle: the outer one when it falls away.)
			var col := ic if st < 0 else ic - 1
			for r in range(prow + st, row, st):
				path.append(Vector2i(col, r))
		path.append(Vector2i(ic, row))
		prow = row
	# (Each cell: 0 free for a stake, 1 a road's, 2 nothing (a building, the sea, off the map). A road's gap is
	# narrowed to its middle W_PAL_GAP cells, the stakes across the rest of it.)
	var kind := PackedByteArray()
	kind.resize(path.size())
	for k in path.size():
		var pt0: Vector2i = path[k]
		var kk := 0 if pt0.y >= 0 and pt0.y + 1 < oh else 2
		if kk == 0:
			for dj in 2:
				var c3 := (pt0.y + dj) * ow + pt0.x
				if blk[c3] != 0 or obs[c3] != C_OPEN:
					kk = 2
				elif keep[c3] != 0 and kk == 0:
					kk = 1
		kind[k] = kk
	var gw := W_PAL_GAP
	if gw > 0:
		var k1 := 0
		while k1 < path.size():
			if kind[k1] != 1:
				k1 += 1
				continue
			var k2 := k1
			while k2 + 1 < path.size() and kind[k2 + 1] == 1:
				k2 += 1
			var l := k2 - k1 + 1
			if l > gw + 1:
				var m0 := k1 + (l - gw) / 2
				for q in range(k1, k2 + 1):
					if q < m0 or q >= m0 + gw:
						kind[q] = 0
			k1 = k2 + 1
	var run: Array = []
	for k in path.size():
		var pt: Vector2i = path[k]
		var ok := kind[k] == 0
		if ok:
			run.append(pt)
		if (not ok or k == path.size() - 1) and run.size() >= 2:
			_w_stakes(wc, run)
		if not ok:
			run = []


## A road's ends beyond the landward edge: street mouths [x, y, the way out].
static func _tp_mouth(o: Dictionary, pts: PackedInt32Array, mouths: Array) -> void:
	var n := pts.size()
	if n < 4:
		return
	if pts[n - 1] >= _w_bot(o, pts[n - 2]) + 6:
		mouths.append([pts[n - 2], pts[n - 1], FM.atan2_a(pts[n - 1] - pts[n - 3], pts[n - 2] - pts[n - 4])])
	if pts[1] >= _w_bot(o, pts[0]) + 6:
		mouths.append([pts[0], pts[1], FM.atan2_a(pts[1] - pts[3], pts[0] - pts[2])])


## The plaza's civic piece (the plan's church, cathedral ...) as the town's church: a stone B_TEMPLE (held as
## any church) of the piece's size at its place, else beside the plaza (the generated maps' places).
static func _tp_west_civic(wc: Dictionary, p: Dictionary, chd: int) -> bool:
	var o: Dictionary = wc["o"]
	var g := tp_geom(p)
	var cv: Dictionary = g["civic"]
	var pn := str(cv["p"])
	if tp_kit_name(pn) == "":
		return false
	var ft := tp_foot(pn)
	var w := int(ft[0]) * TP_PIECE_PM / 1000
	var d := int(ft[1]) * TP_PIECE_PM / 1000
	var px: int = o["px"]
	var py: int = o["py"]
	var hs: int = o["hs"]
	var face := int(cv["face"])
	var x := int(o["cx"]) + int(cv["bx"])
	var y := int(o["cy"]) + int(cv["by"])
	if _tp_block_near(wc, pn, x, y, face, w, d, B_TEMPLE, chd, MAT_STONE, false, TP_PIECE_PM):
		return true
	# (Beside the plaza: its landward side, then the others, the front to the plaza.)
	for q in 4:
		var a: int = [256, 768, 0, 512][q]
		var r := hs + d / 2 + 3
		if _tp_block(wc, pn, px + FM.cos_a(a) * r / FM.TRIG_ONE, py + FM.sin_a(a) * r / FM.TRIG_ONE, (a + 512) & 1023,
				w, d, B_TEMPLE, chd, MAT_STONE, false, TP_PIECE_PM):
			return q == 1
	return false


## The plan's house slots as the town's first houses (before the lot filler): a house of the slot's kind at
## each, its front to the nearest street, where it fits.
static func _tp_west_lots(wc: Dictionary, p: Dictionary, roads: Array) -> void:
	var o: Dictionary = wc["o"]
	var g := tp_geom(p)
	var rng: PackedInt32Array = wc["rng"]
	var founder: int = wc["founder"]
	var cx: int = o["cx"]
	var cy: int = o["cy"]
	for lt in g["lots"]:
		var la: Array = lt
		var x := cx + int(la[0])
		var y := cy + int(la[1])
		# The nearest street point and the street's way there.
		var bd := 1 << 30
		var ex := FM.TRIG_ONE
		var ey := 0
		var sx := x
		var sy := y
		for r in roads:
			var rp: PackedInt32Array = r[0]
			for q in range(rp.size() / 2 - 1):
				var mx := (rp[q * 2] + rp[q * 2 + 2]) / 2
				var my := (rp[q * 2 + 1] + rp[q * 2 + 3]) / 2
				var dd := FM.approx_len(mx - x, my - y)
				if dd < bd:
					bd = dd
					var l := maxi(FM.approx_len(rp[q * 2 + 2] - rp[q * 2], rp[q * 2 + 3] - rp[q * 2 + 1]), 1)
					ex = (rp[q * 2 + 2] - rp[q * 2]) * FM.TRIG_ONE / l
					ey = (rp[q * 2 + 3] - rp[q * 2 + 1]) * FM.TRIG_ONE / l
					sx = mx
					sy = my
		var hh := int(la[3])
		var dens := _w_dens(wc, x, y)
		var kd := B_HOUSE if hh % 5 != 0 else (B_SHOP if dens >= 40 else B_SHACK)
		var sz := _w_size(rng, kd)
		var mat := _w_mat(rng, kd, founder)
		# (n from the street into the lot: toward the slot.)
		var nx := -ey
		var ny := ex
		if (x - sx) * nx + (y - sy) * ny < 0:
			nx = -nx
			ny = -ny
		var ax := x * 100 - ex * sz.x * 50 / FM.TRIG_ONE - nx * sz.y * 50 / FM.TRIG_ONE
		var ay := y * 100 - ey * sz.x * 50 / FM.TRIG_ONE - ny * sz.y * 50 / FM.TRIG_ONE
		_w_put(wc, ax, ay, ex, ey, nx, ny, sz.x, sz.y, kd, sz.z, mat, -1)


## A plan street leaves the town within `r` m (across) of x: a generated cross street there is not needed.
static func _tp_near_mouth(mouths: Array, x: int, r: int) -> bool:
	for m in mouths:
		if absi(int((m as Array)[0]) - x) < r:
			return true
	return false


## A walled plan town's landmarks (_city_plan, plan mode): the plaza's civic piece in the temple's stead (the
## owner's shrine at the plan's place, the piece's size, where it fits; else the generated temple stays); the
## landmark fort that is the citadel drawn on it; the other landmarks as stone blocks at their places (axis
## along their front), appended to `lm` ([kind, x0, y0, x1, y1, style], placed with the rest) and to the view's
## pieces.
static func _tp_rome_marks(g: Dictionary, lm: Array, pieces: Array, inside: PackedByteArray, keep: PackedByteArray,
		occ: PackedByteArray, obs: PackedByteArray, ow: int, oh: int, cx: int, cy: int, owner: int, cit: Dictionary, t: int,
		tp_cit: String, walls: int, px: int, py: int, ahs: int) -> void:
	var rect := func(pn: String, x: int, y: int, face: int) -> Array:
		var ft := tp_foot(pn)
		var w := int(ft[0]) * TP_PIECE_PM / 1000
		var d := int(ft[1]) * TP_PIECE_PM / 1000
		# (Its front along y when the face is mostly up or down, else along x.)
		if absi(FM.sin_a(face)) < absi(FM.cos_a(face)):
			var tmp := w
			w = d
			d = tmp
		return [x - w / 2, y - d / 2, x + (w + 1) / 2, y + (d + 1) / 2]
	var fit := func(r: Array) -> bool:
		return _rect_free(inside, keep, occ, ow, oh, r[0], r[1], r[2], r[3])
	# (Outside the walls: open ground, none of it inside, the walls and ditch, the roads kept.)
	var fit_out := func(r: Array) -> bool:
		var x0 := int(r[0])
		var y0 := int(r[1])
		var x1 := int(r[2])
		var y1 := int(r[3])
		if x0 < 4 or y0 < 4 or x1 > ow * 2 - 4 or y1 > oh * 2 - 4:
			return false
		for j in range(y0 / 2 - 1, (y1 + 1) / 2 + 1):
			for i in range(x0 / 2 - 1, (x1 + 1) / 2 + 1):
				var c := j * ow + i
				if inside[c] != 0 or keep[c] != 0 or occ[c] != 0 or obs[c] != C_OPEN:
					return false
		return true
	var cv: Dictionary = g["civic"]
	var cpn := str(cv["p"])
	if tp_kit_name(cpn) != "" and not lm.is_empty() and int((lm[0] as Array)[0]) == B_TEMPLE:
		var cxp := cx + int(cv["bx"])
		var cyp := cy + int(cv["by"])
		var face := int(cv["face"])
		var r1: Array = rect.call(cpn, cxp, cyp, face)
		if not fit.call(r1):
			# (Beside its place off the street, else on a side of the plaza, its front to the plaza.)
			var ft0 := tp_foot(cpn)
			var off := maxi(int(ft0[0]), int(ft0[1])) * TP_PIECE_PM / 1000 / 2 + 7
			var cands: Array = [[cxp + off, cyp, face], [cxp - off, cyp, face], [cxp, cyp + off, face], [cxp, cyp - off, face]]
			for q in 4:
				var a: int = [768, 256, 512, 0][q]
				var rr := ahs + off + 1
				cands.append([px + FM.cos_a(a) * rr / FM.TRIG_ONE, py + FM.sin_a(a) * rr / FM.TRIG_ONE, (a + 512) & 1023])
			for cd in cands:
				var rc: Array = rect.call(cpn, int(cd[0]), int(cd[1]), int(cd[2]))
				if fit.call(rc):
					r1 = rc
					face = int(cd[2])
					break
		if fit.call(r1):
			_mark_rect(occ, ow, oh, r1[0], r1[1], r1[2], r1[3])
			lm[0] = [B_PIECE, r1[0], r1[1], r1[2], r1[3], owner]
			pieces.append([tp_index(cpn), (int(r1[0]) + int(r1[2])) / 2, (int(r1[1]) + int(r1[3])) / 2, face, TP_PIECE_PM,
				maxi(int(r1[2]) - int(r1[0]), int(r1[3]) - int(r1[1])) / 2, 0])
	var lms: Array = g["landmarks"]
	var cit_done := false
	for d in lms:
		var dd: Dictionary = d
		var pn := str(dd["p"])
		var kn := tp_kit_name(pn)
		if kn == "" or str(dd["kind"]) == "wall":
			continue
		if not cit_done and pn == tp_cit and not cit.is_empty():
			# (The citadel is this fort: its piece over the ring.)
			var ft2 := tp_foot(pn)
			var rr := int(cit["rc"]) + t / 2
			pieces.append([tp_index(pn), int(cit["x"]), int(cit["y"]), int(dd["face"]), 2 * rr * 1000 / maxi(maxi(int(ft2[0]), int(ft2[1])), 1),
				rr, 1])
			cit_done = true
			continue
		if str(dd["kind"]) == "fort" and walls > 0 and not cit.is_empty() and FM.approx_len(cx + int(dd["bx"]) - int(cit["x"]),
				cy + int(dd["by"]) - int(cit["y"])) < int(cit["rc"]) + 30:
			continue  # (on the citadel's ground)
		var x := cx + int(dd["bx"])
		var y := cy + int(dd["by"])
		var r2: Array = rect.call(pn, x, y, int(dd["face"]))
		var ok := false
		for k in [0, 1, -1, 2, -2, 3, -3, 4]:
			# (Nudged toward the plaza or away where it does not fit; outside the walls, on open ground.)
			var qx := x + (cx - x) * int(k) / 10
			var qy := y + (cy - y) * int(k) / 10
			r2 = rect.call(pn, qx, qy, int(dd["face"]))
			if fit.call(r2) or fit_out.call(r2):
				ok = true
				break
		if not ok:
			continue
		_mark_rect(occ, ow, oh, r2[0], r2[1], r2[2], r2[3])
		lm.append([B_PIECE, r2[0], r2[1], r2[2], r2[3], owner])
		pieces.append([tp_index(pn), (int(r2[0]) + int(r2[2])) / 2, (int(r2[1]) + int(r2[3])) / 2, int(dd["face"]), TP_PIECE_PM,
			maxi(int(r2[2]) - int(r2[0]), int(r2[3]) - int(r2[1])) / 2, 0])
