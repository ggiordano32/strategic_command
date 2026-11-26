extends RefCounted
## Campaign AI for the non-player factions (deterministic: reads the state,
## acts through the same rules as the players, uses only the state's RNG,
## iterates in index order). Independent regions never act.
##
## Each AI turn (act()):
##  1. merge armies standing together;
##  2. build: one construction per region, cheapest useful first, keeping a
##     reserve; walls where threatened, farms and markets for money, the
##     military buildings of its preferred lines in its recruiting centres;
##     first the military build-up at its best centre (_buildup: a Range 2,
##     a Workshop for engines and the wagon; docs/AI.md 23);
##  3. recruit to a budget: army upkeep up to UPKEEP_SHARE of income (scaled by
##     the aggression setting and the number of wars), units by the faction's
##     preferred mix, best tier the buildings allow, where the armies are
##     (a line the centre lacks the building for at the next centre that
##     has it); first a wagon for each army with WAGON_MIN missile units;
##  4. move: armies whose region is threatened stay; otherwise attack an
##     adjacent hostile region (land or sea) when the armies that can reach
##     it this turn are ATTACK_RATIO times its defence (garrison, armies there
##     and half the hostile armies next to it); else gather towards the best
##     target, or march to the frontier.
## With sieges (state version 4) the move step is _move_sieges(): first the
## sieges (join our sieges with free armies next to them; assault when the
## ratio is met, or when the garrison is starving and a relief army is near;
## lift and go home before a stronger relief army when the odds are poor;
## never maintain past the supplies + SIEGE_PATIENCE turns: then assault or
## lift; sally from our own besieged cities when garrison and armies inside
## outnumber the besiegers by the ratio; relieve them when the odds favour
## it), then attacks: assault when the ratio is met, else lay siege when the
## armies bring half the ratio and another army can arrive within two turns.
## With the continuous overworld (state version 6) the move step is
## _move_grid() (see there: static distance fields, hunting field armies,
## gathering, raids in the raiding stance, screens, forced marches,
## fortifying); it runs before the recruiting, which then puts recruits
## only into armies that hold this turn or raises a new army (the mustering
## rule, _recruit_order).
## Diplomacy (diplomacy()): peace when losing a long war, trade with
## neighbours at peace, and opportunistic wars on weaker neighbours, paced
## (no wars in the first turns, at most one new war on the players every few
## turns, few wars at a time). State format 10 (campaign/cdip.gd): never a
## war on a faction it regards CDip.NO_WAR_REGARD or more, twice the chance
## on one it regards CDip.HATE_REGARD or less; a threatened AI proposes an
## alliance (CP.ALLY_PROPOSE, settings ai_alliances); answers (why()) need
## the score regard + repute at each treaty's floor. Wars the AI can cover
## (format 10, docs/AI.md 43; knobs 0 at Easy): no war with a region of ours
## open to the target (war_covered), a better ratio against a trade partner,
## a second war only while every war is winning (_winning), and stretched
## the war won least (_least_winning) asks peace sooner.
## The pack's kin (CData.AI_KIN, the West's tribes; docs/AI.md 59): a war on kin
## needs KIN_WAR_PCT % of the usual ratio.
## The pack's ambitions (CData.AI_AMBITION, the West's tribes; docs/AI.md 61;
## the AMB_* knobs, 0 at Easy): the trade treaty with the kin (proposed every turn,
## accepted below the trust floor: AMB_TREATY), the war on the holder of the
## next region of the list tried first at AMB_WAR_PCT % of the chance
## (ambition_foe), attack targets on the list worth AMB_TARGET_PCT % more
## (the first most), the free armies' frontier march facing the next region,
## and a War lodge 2 / Canoe yard 2 from the reserve (AMB_SPEND_PCT,
## _amb_build). The holds (threat, landings) stay first.
## Easy (docs/AI.md 9; knobs of campaign/cai_profile.gd, the overworld of
## version 6 mainly): cheapest building first, piecemeal recruiting leaning
## to the line it already has, the nearest targets first at lower odds,
## armies sent as they are (no gathering, a turn apart), assaults on
## arrival, no screens, relief, raids or stances, no peace proposals; and
## the deliberate mistakes rolled with CState.rand (_mistake): an army
## marching off from a threatened city or a fresh conquest, one attack at
## poor odds, a turn of recruiting past the income, a war on a stronger
## neighbour. A level whose chance of a mistake is 0 never draws for it.
## Skilled (docs/AI.md 12; the SK_* knobs, 0 at Easy and Average, so those
## levels never run the code below that they gate): hunts count the
## target's supporters within support range (_supporters) and take
## intercepts of a relief at lower odds; the spare armies merge into or
## stand by the strongest army (_rally); gathering points out of the
## enemy's reach next turn and armies the enemy could fall on fall back to
## support (_foes6, _danger, _fall_back); a siege is stormed before a
## relief that can arrive next turn (_relief_soon); recruits lean to what
## beats the enemies' armies (_counter_mix); wars wait for the neighbour's
## armies to be away from the border (_border_weak) and a second front is
## closed by a peace offer (_one_front). It never shelters inside the walls
## (SHELTER_PCT 0: measured, the army is lost with the city).
## Garrisons against landings (docs/AI.md 12.2, 2026-10-23; a pack with
## ships): the threat to a coastal city of ours also counts the troops hostile
## fleets can land at its beach (_sea_threat: carried, or an army of their side
## that can board), so the army in it holds (_hold); an army leaves its
## landmass (a sea lane in Rome, a fleet) only while what stays covers
## SEA_AWAY_PCT of the threat a turn ahead (needed_home); screens and stances
## answer the armies' threat only (SEA_SCREEN 0).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const UT := preload("res://sim/unit_types.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CP := preload("res://campaign/cai_profile.gd")
const CChars := preload("res://campaign/cchars.gd")
const CSea := preload("res://campaign/csea.gd")
const CLanes := preload("res://campaign/clanes.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CDip := preload("res://campaign/cdip.gd")

## The lines added since the step-4 goldens, recruited only through a
## faction's mix (never as _any_type's fallback): camels, elephants (both
## 2026-10-09), light horse and slingers (5b, 2026-10-09), the general
## (5b.3, 2026-10-09; also left out of the mix with CData.no_generals), war
## dogs (5b.4, 2026-10-09; also left out with CData.no_dogs), scorpions and
## gastraphetes (4f.3, 2026-10-09; also left out with CData.no_light_art).
const BEAST_LINES: Array[String] = ["camel", "camel_archer", "elephant", "cav_missile", "sling", "general", "dogs",
	"light_art", "belly_bow"]
## Test switch (tests/campaign_sim.gd --no-beasts): recruit none of them,
## to show that only their recruitment changes a run.
static var no_beasts := false
## Test switch (tests/campaign_test.gd goldens, tests/campaign_sim.gd
## --no-buildup): no military build-up, wagons or raising a line at another
## centre (docs/AI.md 23), as if BU_RANGE, BU_WORKSHOP and WAGON_MIN were 0.
static var no_buildup := false
## Test switch (the ambition probe, docs/AI.md 61): the free armies' frontier march ignores the ambition.
static var no_amb_march := false
## Test switch (tests/campaign_sim.gd --no-water): amphibious armies plan with
## the land fields only, as before docs/AI.md 34.
static var no_water := false

# Every ratio, odds cutoff, turn count, share and weight the AI decides with
# is a knob of the faction's skill / personality profile
# (campaign/cai_profile.gd, read as kn[CP.X] with kn = CP.of(st, f)); the
# names in capitals in the comments are those knobs.


## Armies the fleet AI (campaign/cai_fleet.gd) has planned this turn (they
## march to meet their fleet): _move_grid leaves them alone. Reset each act.
static var fleet_reserved := {}


## moves (state version 5): the faction's move orders are appended here
## ([army, dest, faction, mode, persist]) and run later with every AI
## faction's moves in rounds (cturn step 5); older states move at once.
## fmoves (a pack with ships): its fleets' voyages ([fleet, dest, faction,
## persist, tgt], campaign/cai_fleet.gd), run before the moves.
static func act(st: Dictionary, f: int, moves: Array = [], fmoves: Array = []) -> void:
	if not CState.alive(st, f) or CState.is_human(st, f):
		return
	_merge(st, f)
	_cut_debt(st, f)
	_build(st, f)
	if CState.grid_on(st):
		# Version 6: the moves are planned first, so the recruits go into
		# armies that hold this turn (the mustering rule: an army taking
		# recruits cannot march this turn; see _recruit_order).
		fleet_reserved = {}
		var cx := {}
		if st.has("fleets"):
			cx = _context6(st, f)  # (shared with the fleet AI: one pass over the enemies)
			(load("res://campaign/cai_fleet.gd") as GDScript).call("act", st, f, moves, fmoves, cx)
		_move_grid(st, f, moves, cx)
		for o in retrain_orders(st, f, moves):
			CRules.apply_order(st, f, o)
		_recruit(st, f, moves)
		_characters(st, f, moves)
		return
	_recruit(st, f)
	if CState.moves_on(st):
		_move_free(st, f, moves)
	else:
		_move(st, f)


# ----------------------------------------------------------- assessment ---

## Strength of the hostile armies next to region r (land or sea), seen by f.
static func threat(st: Dictionary, f: int, r: int) -> int:
	var t := 0
	for e in CData.adjacent(r):
		for a in CState.armies_in(st, int(e[0])):
			if CState.at_war(st, f, int(a["f"])):
				t += CState.strength(a)
	return t


## Defence of region r: garrison (with walls and ground) and armies there.
static func defence(st: Dictionary, r: int) -> int:
	var o := CState.owner(st, r)
	var d := CBattle.garrison_strength(st, r)
	for a in CState.armies_in(st, r):
		if CState.friendly(st, int(a["f"]), o):
			d += CState.strength(a)
	return d * (100 + CBattle.ground_bonus(r)) / 100


static func faction_strength(st: Dictionary, f: int) -> int:
	var s := 0
	for a in st["armies"]:
		if int(a["f"]) == f:
			s += CState.strength(a)
	for r in CState.regions_of(st, f):
		s += CBattle.garrison_strength(st, r) / 3
	return s


static func wars(st: Dictionary, f: int) -> Array[int]:
	var out: Array[int] = []
	for g in CState.nf():
		if g != f and CState.alive(st, g) and CState.at_war(st, f, g):
			out.append(g)
	return out


## Value of region r to faction f (f < 0: the default profile's weights).
static func region_value(st: Dictionary, r: int, f: int = -1) -> int:
	var kn := CP.of(st, f)
	var v := int(CData.REGIONS[r]["wealth"]) * kn[CP.VAL_WEALTH] + int(st["regions"][r]["level"]) * kn[CP.VAL_LEVEL]
	if CData.KEY_CITIES.has(str(CData.REGIONS[r]["key"])):
		v += kn[CP.VAL_KEY]
	return v


static func _aggr(st: Dictionary) -> int:
	return clampi(int(st["settings"].get("ai_aggression", 100)), 30, 200)


# ---------------------------------------------------------------- merge ---

static func _merge(st: Dictionary, f: int) -> void:
	var mine := CState.armies_of(st, f)
	var band := CP.of(st, f)[CP.AMPHIB_BAND] != 0 and CData.ships_on()  # (docs/AI.md 34: a band stays amphibious)
	for i in mine.size():
		var a: Dictionary = mine[i]
		if CState.army_index(st, int(a["id"])) < 0 or int(a["busy"]) != 0:
			continue
		for j in range(i + 1, mine.size()):
			var b: Dictionary = mine[j]
			if CState.army_index(st, int(b["id"])) < 0 or int(b["busy"]) != 0:
				continue
			if CState.grid_on(st):
				if CGrid.cheb(CState.cell(a), CState.cell(b)) > 1:
					continue
			elif int(b["r"]) != int(a["r"]):
				continue
			if band and CRules.amphibious(st, a) != CRules.amphibious(st, b):
				continue
			if CState.unit_count(a) + CState.unit_count(b) <= CData.ARMY_MAX:
				CRules.apply_order(st, f, {"t": "merge", "army": int(b["id"]), "into": int(a["id"])})


## In debt with upkeep above income: disband the weakest units (the most
## depleted first) until upkeep fits the income.
static func _cut_debt(st: Dictionary, f: int) -> void:
	if int(st["factions"][f]["treasury"]) >= 0:
		return
	var inc := int(CRules.income(st, f)["total"])
	var up := CRules.upkeep(st, f)
	var guard := 0
	var keep_pct := CP.of(st, f)[CP.CUT_DEBT_PCT]
	var care := CP.of(st, f)[CP.VET_CARE] > 0
	while up > inc * keep_pct / 100 and guard < 40:
		guard += 1
		var best_a := {}
		var best_k := -1
		var best_n := 1 << 30
		for a in CState.armies_of(st, f):
			if int(a["busy"]) != 0 or CRules.siege_role(st, a) != 0:
				continue
			for k in CState.unit_count(a):
				var n := int(a["units"][k]["n"]) * 100 / maxi(UT.size_of(CState.unit_type(a["units"][k])), 1)
				if care and (a["units"][k] as Dictionary).has("xp"):
					n += 1000 * CState.vet_level(a["units"][k])  # (veterancy: the levelled last, the higher level later)
				if n < best_n:
					best_n = n
					best_a = a
					best_k = k
		if best_k < 0:
			return
		up -= CState.upkeep_of(CState.unit_type(best_a["units"][best_k]))
		CRules.apply_order(st, f, {"t": "disband", "army": int(best_a["id"]), "units": [best_k]})


## (Veterancy, docs/AI.md 74; CP.RETRAIN) The Retrain orders faction f gives this turn: each Seasoned or better
## tier-1 unit (CRules.retrain_info) of an army holding (not in `moves`, not in a battle) at its settlement, in army
## and unit order, while the treasury stays above the recruiting reserve and a turn's upkeep. [] at Easy, without
## veterancy or the overworld.
static func retrain_orders(st: Dictionary, f: int, moves: Array = []) -> Array:
	var out: Array = []
	var kn := CP.of(st, f)
	if kn[CP.RETRAIN] == 0 or not CRules.vet_on(st) or not CState.grid_on(st):
		return out
	var marching := {}
	for mv in moves:
		if int(mv[2]) == f:
			marching[int(mv[0])] = 1
	var money := int(st["factions"][f]["treasury"])
	var floor_gold := maxi(_reserve(st, f) / maxi(kn[CP.RECRUIT_RESERVE_DIV], 1), CRules.upkeep(st, f))
	for a in CState.armies_of(st, f):
		if marching.has(int(a["id"])) or int(a["busy"]) != 0:
			continue
		for k in CState.unit_count(a):
			if CState.vet_level(a["units"][k]) < CRules.RETRAIN_LEVEL:
				continue
			var info := CRules.retrain_info(st, f, int(a["id"]), k)
			if info.has("why") or money - int(info["cost"]) < floor_gold:
				continue
			money -= int(info["cost"])
			out.append({"t": "retrain", "army": int(a["id"]), "unit": k})
	return out


# ---------------------------------------------------------------- build ---

static func _reserve(st: Dictionary, f: int) -> int:
	return CRules.upkeep(st, f) * CP.of(st, f)[CP.RESERVE_TURNS]


## Faction f's regions in build order: richest (BUILD_CAPITAL_W more for the capital) first, ties by index.
static func _build_regions(st: Dictionary, f: int, kn: PackedInt32Array) -> Array[int]:
	var regions := CState.regions_of(st, f)
	var cap_w: int = kn[CP.BUILD_CAPITAL_W]
	regions.sort_custom(func(a, b):
		var va := region_value(st, a, f) + (cap_w if CData.is_capital(a) else 0)
		var vb := region_value(st, b, f) + (cap_w if CData.is_capital(b) else 0)
		return va > vb or (va == vb and a < b))
	return regions


static func _build(st: Dictionary, f: int) -> void:
	var kn := CP.of(st, f)
	var regions := _build_regions(st, f, kn)
	var mix: Dictionary = CData.FACTIONS[f]["mix"]
	var spent := 0
	var budget := (int(st["factions"][f]["treasury"]) - _reserve(st, f)) * kn[CP.BUILD_BUDGET_PCT] / 100
	# The military build-up first (docs/AI.md 23): its next building at its
	# centre, from its own budget; waiting for money (BU_SAVE) nothing else
	# is built; and a new building there keeps the centre's last free slot.
	if kn[CP.AMB_SPEND_PCT] > 0:
		# (docs/AI.md 61) The ambition's buildings first, from the treasury down to (100 - AMB_SPEND_PCT) % of
		# the reserve.
		var ab := _amb_build(st, f, regions)
		if not ab.is_empty():
			var ai := CRules.build_info(st, f, ab[0], ab[1])
			var low := _reserve(st, f) * (100 - kn[CP.AMB_SPEND_PCT]) / 100
			if not ai.has("why") and int(st["factions"][f]["treasury"]) - int(ai["cost"]) >= low \
					and CRules.apply_order(st, f, {"t": "build", "r": ab[0], "chain": ab[1]}) == "":
				spent += int(ai["cost"])
	var bu := [] if no_buildup else _buildup(st, f, regions, mix, kn)
	var keep := -1  # region whose last free slot is kept for the build-up
	if not bu.is_empty():
		var bi := CRules.build_info(st, f, bu[0], bu[1])
		var bb := (int(st["factions"][f]["treasury"]) - _reserve(st, f)) * kn[CP.BU_BUDGET_PCT] / 100
		if kn[CP.BU_LINE_TREASURY] > 0 and _deep_line_chain(f, mix, int(bu[1])):
			bb = int(st["factions"][f]["treasury"])  # (docs/AI.md 39: a one-off building, the reserve left out)
		if int(bi.get("level", 0)) == 1 and _free_slots(st, bu[0]) == 1:
			keep = bu[0]
		if not bi.has("why") and int(bi["cost"]) <= bb:
			if CRules.apply_order(st, f, {"t": "build", "r": bu[0], "chain": bu[1]}) == "":
				spent += int(bi["cost"])
		elif kn[CP.BU_SAVE] != 0 and bu.size() < 3 and (not bi.has("why") or str(bi["why"]) == "not enough money") \
				and CState.battle_at(st, bu[0]).is_empty():
			return  # (a pack build-up line's goal, [site, chain, 1], never holds the rest: docs/AI.md 34)
	for r in regions:
		if not CState.battle_at(st, r).is_empty():
			continue
		var want: Array[int] = []
		var thr := threat(st, f, r)
		if thr > defence(st, r) / kn[CP.WALLS_THREAT_DIV]:
			want.append(CData.WALLS)
		var centre := CData.is_capital(r) or int(st["regions"][r]["level"]) >= CData.TOWN
		if centre and kn[CP.RANGE_FIRST_PCT] > 0 and CState.building(st, r, CData.RANGE) == 0 \
				and _range_heavy(mix, kn[CP.RANGE_FIRST_PCT]):
			want.append(CData.RANGE)  # (docs/AI.md 34: the main line is raised at a Range)
		want.append(CData.FARM)
		want.append(CData.MARKET)
		if centre:
			for c in [CData.BARRACKS, CData.STABLES, CData.RANGE]:
				if _wants_chain(mix, c) and not want.has(c):
					want.append(c)
			if _wants_engines(mix):
				want.append(CData.WORKSHOP)
		if kn[CP.BUILD_CHEAPEST] != 0:
			want = _by_cost(st, f, r, want)
		for c in want:
			if r == keep and c != CData.WALLS and CState.building(st, r, c) == 0:
				continue  # (the last free slot is the build-up's)
			var info := CRules.build_info(st, f, r, c)
			if info.has("why"):
				continue
			if spent + int(info["cost"]) > budget:
				continue
			if CRules.apply_order(st, f, {"t": "build", "r": r, "chain": c}) == "":
				spent += int(info["cost"])
				break


## The mix has engines (bolt or stone throwers, or scorpions: their test
## switches leave them out).
static func _wants_engines(mix: Dictionary) -> bool:
	return mix.has("bolt") or mix.has("stone") or (mix.has("light_art") and not CData.no_light_art and not no_beasts) \
		or mix.has("light_gun") or mix.has("field_gun") or mix.has("mortar")


## The military build-up (docs/AI.md 23): the next [region, chain] to build
## ([] none): a Range up to BU_RANGE when the mix has a Range line, then a
## Workshop up to BU_WORKSHOP when the mix has engines or the faction fields
## WAGON_MIN missile units (for the wagon), then Barracks 2 when it raises
## heroes (CHAR_HERO; AI.md 24). Each at the first centre of
## `regions` (richest and capital first) that has that building, else the
## first with a free slot. It waits while that centre lacks a farm, or a
## market while it has a free slot (the economy first, then the chain).
static func _buildup(st: Dictionary, f: int, regions: Array[int], mix: Dictionary, kn: PackedInt32Array) -> Array:
	var goals: Array = []
	if kn[CP.BU_RANGE] > 0 and _wants_chain(mix, CData.RANGE):
		goals.append([CData.RANGE, kn[CP.BU_RANGE]])
	if kn[CP.BU_WORKSHOP] > 0 and (_wants_engines(mix) or (kn[CP.WAGON_MIN] > 0 and _missiles_of(st, f) >= kn[CP.WAGON_MIN])):
		goals.append([CData.WORKSHOP, kn[CP.BU_WORKSHOP]])
	if kn[CP.TRAIN_WS] > 0 and regions.size() >= kn[CP.BU_LINE_REGIONS] and faces_walls(st, f):
		# (docs/AI.md 76) The siege train: the Workshop to the level of the first wall-breaking gun row (Rome's stone
		# throwers at 2, the West's culverins at 2), saved for like the Workshop goal; a deeper one (the mortars' 3) is
		# the pack line goals' (below).
		var trow := train_row(f)
		if not trow.is_empty() and int(trow[2]) <= kn[CP.TRAIN_WS]:
			goals.append([CData.WORKSHOP, int(trow[2])])
	if kn[CP.CHAR_HERO] > 0:
		# Heroes (CData.CHAR_NEEDS) come from Barracks 2: a faction that
		# raises them wants one at its military centre (after the above).
		# The West's (docs/AI.md 38): a shaman's Barracks 1 for the natives;
		# the others keep the Barracks 2 they wanted before batch 3 (a sea
		# captain's Shipyard comes from the fleet AI, the Spanish raise no
		# hero, but the Dutch and English marines and the veteran pikes need
		# it: without it the Dutch were eliminated 21 times in 144 seeds
		# against 6; docs/AI.md 39).
		if CData.pack == "west" and CChars.allowed("shaman", f):
			goals.append([CData.BARRACKS, int(CData.CHAR_NEEDS["shaman"][1])])
		else:
			goals.append([CData.BARRACKS, int(CData.CHAR_NEEDS["hero_foot"][1])])
	if kn[CP.BU_LINE_MAX] > 0 and regions.size() >= kn[CP.BU_LINE_REGIONS]:
		# (docs/AI.md 34) The pack's build-up lines in the mix (the West's
		# mortars, Workshop 3; grenadiers, Barracks 3): their chain to the
		# level their first tier needs.
		for line in CData.AI_BUILDUP_LINES:
			if not mix.has(str(line)):
				continue
			var nd := _line_entry(f, str(line))
			if not nd.is_empty():
				goals.append([int(nd[0]), mini(int(nd[1]), kn[CP.BU_LINE_MAX]), 1])
	for g in goals:
		var c: int = g[0]
		if CData.chain_cap(f, c) < 1:
			continue  # (a chain this faction has no use for)
		var site := -1
		for r in regions:
			if _centre(st, r) and CState.building(st, r, c) > 0:
				site = r
				break
		if site < 0:
			for r in regions:
				if _centre(st, r) and _free_slots(st, r) > 0:
					site = r
					break
		if site < 0 or CState.building(st, site, c) >= mini(int(g[1]), CData.chain_cap(f, c)):
			continue
		if CState.building(st, site, CData.FARM) < 1 \
				or (CState.building(st, site, CData.MARKET) < 1 and _free_slots(st, site) > 1):
			return []
		if (g as Array).size() > 2:
			return [site, c, 1]  # (a line goal: built when affordable, no saving for it)
		return [site, c]
	return []


## (docs/AI.md 76) Faction f faces walls: a settlement with walls 2 or more held by an enemy at war with f or by
## no faction, or a siege of f's standing.
static func faces_walls(st: Dictionary, f: int) -> bool:
	for sg in st["sieges"]:
		if int(sg["f"]) == f:
			return true
	for r in CData.region_count():
		if CState.walls(st, r) < 2:
			continue
		var o := CState.owner(st, r)
		if o < 0 or (o != f and CState.at_war(st, f, o)):
			return true
	return false


## (docs/AI.md 76) Faction f's first wall-breaking gun row: [line, unit key, Workshop level] of the GUN_LINES row
## (the first tier of each line its roster has) made at the lowest Workshop level ([] none; a row that needs
## another chain first, as the landed naval guns' Shipyard, counts by its Workshop level).
static func train_row(f: int) -> Array:
	var best: Array = []
	for line in GUN_LINES:
		for tier in [1, 2, 3]:
			var key := CState.roster_type(f, line, tier)
			if key == "":
				continue
			var nd := CRules.needs(key)
			if _wall_gun(UT.index_of(key)) and int(nd[0]) == CData.WORKSHOP \
					and (best.is_empty() or int(nd[1]) < int(best[2])):
				best = [line, key, int(nd[1])]
			break
	return best


## (docs/AI.md 76, CP.BU_FUND_TURNS) The money recruiting leaves in the treasury this turn for the build-up's next
## Workshop step above BU_WORKSHOP (the siege train, the mortars), on top of the recruiting reserve: that step's price
## plus the rest of the full reserve (the build pays from the money above the reserve), when the price is at most
## BU_FUND_TURNS turns of income, the step can be built but for the money, and the faction is safe (_fund_safe); else 0.
static func _fund(st: Dictionary, f: int, kn: PackedInt32Array, inc: int) -> int:
	if kn[CP.BU_FUND_TURNS] <= 0 or no_buildup or inc <= 0:
		return 0
	var bu := _buildup(st, f, _build_regions(st, f, kn), CData.FACTIONS[f]["mix"], kn)
	if bu.is_empty() or int(bu[1]) != CData.WORKSHOP:
		return 0
	var bi := CRules.build_info(st, f, int(bu[0]), int(bu[1]))
	if not bi.has("cost") or int(bi["cost"]) > inc * kn[CP.BU_FUND_TURNS]:
		return 0
	if int(bi["level"]) <= kn[CP.BU_WORKSHOP] and not (kn[CP.TRAIN_WS] > 0 and faces_walls(st, f) and not train_row(f).is_empty()):
		return 0  # (the Workshop's first levels are saved for only on the way to the siege train)
	if not _fund_safe(st, f, kn):
		return 0
	return int(bi["cost"]) + _reserve(st, f) - _reserve(st, f) / kn[CP.RECRUIT_RESERVE_DIV]


## Faction f may save for a building: at peace, or its strength at least BU_FUND_SAFE_PCT % of all its enemies'.
static func _fund_safe(st: Dictionary, f: int, kn: PackedInt32Array) -> bool:
	var foes := 0
	for g in wars(st, f):
		foes += faction_strength(st, g)
	return faction_strength(st, f) * 100 >= foes * kn[CP.BU_FUND_SAFE_PCT]


## (docs/AI.md 61) The pack's ambitions. The first region of f's ambition list f does not hold (-1: none, or
## no list).
static func ambition_next(st: Dictionary, f: int) -> int:
	for r in CData.ambition_regions(f):
		if CState.owner(st, r) != f:
			return r
	return -1


## The first region of the list not friendly to f (an attack target: independents too; -1 none).
static func _amb_target(st: Dictionary, f: int) -> int:
	for r in CData.ambition_regions(f):
		if not CState.friendly(st, f, CState.owner(st, r)):
			return r
	return -1


## The faction holding the first region of f's list that f does not hold and whose holder is a live faction
## (not independent), not of f's kin and not friendly: the war the ambition wants (-1 none).
static func ambition_foe(st: Dictionary, f: int) -> int:
	for r in CData.ambition_regions(f):
		var o := CState.owner(st, r)
		if o == f or o < 0 or CData.kin(f, o) or CState.friendly(st, f, o) or not CState.alive(st, o):
			continue
		return o
	return -1


## The % added to the value of attack target t for f: AMB_TARGET_PCT for the first region of the list, scaled
## by position (pct x (n - i) / n; 0 off the list).
static func ambition_pct(f: int, t: int, kn: PackedInt32Array) -> int:
	if kn[CP.AMB_TARGET_PCT] <= 0:
		return 0
	var lst := CData.ambition_regions(f)
	var i := lst.find(t)
	if i < 0:
		return 0
	return kn[CP.AMB_TARGET_PCT] * (lst.size() - i) / lst.size()


## Region t's value to f with the ambition's share (ambition_pct).
static func _amb_value(st: Dictionary, f: int, t: int, kn: PackedInt32Array) -> int:
	var v := region_value(st, t, f)
	return v * (100 + ambition_pct(f, t, kn)) / 100


## The ambition's next building ([region, chain]; [] none) while the list has a region f does not hold: a War
## lodge 2 (the poles of the native assault, the tier-2 rows) at the first centre of `regions` with a Barracks,
## once it is a town (a village's chains stop at level 1);
## then, when the next region lies on a landmass where f holds nothing, a Shipyard (Canoe yard) 2 at the first
## port of `regions`. Levels f cannot use are skipped.
static func _amb_build(st: Dictionary, f: int, regions: Array[int]) -> Array:
	var nx := ambition_next(st, f)
	if nx < 0:
		return []
	if CData.chain_cap(f, CData.BARRACKS) >= 2:
		for r in regions:
			if _centre(st, r) and CState.building(st, r, CData.BARRACKS) > 0:
				if CState.building(st, r, CData.BARRACKS) < 2 and int(st["regions"][r]["level"]) >= CData.TOWN:
					return [r, CData.BARRACKS]
				break
	if CData.SHIPYARD >= CData.CHAINS.size() or CData.chain_cap(f, CData.SHIPYARD) < 2:
		return []
	var land := int(CData.REGIONS[nx]["land"])
	for r in regions:
		if int(CData.REGIONS[r]["land"]) == land:
			return []
	for r in regions:
		if CFleet.harbour(r) >= 0:
			if CState.building(st, r, CData.SHIPYARD) < 2:
				return [r, CData.SHIPYARD]
			break
	return []


## Chain c is the Barracks and a pack build-up line in the mix needs its level 3 (CP.BU_LINE_TREASURY; the West:
## England's grenadiers). Not the Workshop: the mortars' Workshop 3 paid so thinned England's and the Spanish lines
## (144 seeds: England's units raised 21.0 -> 18.2, the Dutch eliminated 9 -> 15; docs/AI.md 39).
static func _deep_line_chain(f: int, mix: Dictionary, c: int) -> bool:
	if c != CData.BARRACKS:
		return false
	for line in CData.AI_BUILDUP_LINES:
		if not mix.has(str(line)):
			continue
		var nd := _line_entry(f, str(line))
		if not nd.is_empty() and int(nd[0]) == c and int(nd[1]) >= 3:
			return true
	return false


## [chain, level] the first tier of faction f's `line` needs ([] none).
static func _line_entry(f: int, line: String) -> Array:
	for tier in [1, 2, 3]:
		var key := CState.roster_type(f, line, tier)
		if key != "":
			return CRules.needs(key)
	return []


## A Range line has at least pct % of the mix (RANGE_FIRST_PCT).
static func _range_heavy(mix: Dictionary, pct: int) -> bool:
	for line in CData.LINE_ORDER:
		if mix.has(line) and int(CData.LINE_CHAIN[line]) == CData.RANGE and int(mix[line]) >= pct:
			return true
	return false


static func _centre(st: Dictionary, r: int) -> bool:
	return CData.is_capital(r) or int(st["regions"][r]["level"]) >= CData.TOWN


static func _free_slots(st: Dictionary, r: int) -> int:
	var rs: Dictionary = st["regions"][r]
	return CState.slot_count(r, int(rs["level"])) - (rs["slots"] as Array).size()


## Missile and artillery units (a missile kind, not a wagon) in army a.
static func _missiles(a: Dictionary) -> int:
	var n := 0
	for u in a["units"]:
		var ty := CState.unit_type(u)
		if UT.stat(ty, "m_ak") >= 0 and UT.stat(ty, "wagon") < 0:
			n += 1
	return n


static func _missiles_of(st: Dictionary, f: int) -> int:
	var n := 0
	for a in CState.armies_of(st, f):
		n += _missiles(a)
	return n


static func _has_wagon(a: Dictionary) -> bool:
	for u in a["units"]:
		if UT.stat(CState.unit_type(u), "wagon") >= 0:
			return true
	return false


## The chains of `want` that can be built in r, cheapest first (ties: the
## order given).
static func _by_cost(st: Dictionary, f: int, r: int, want: Array[int]) -> Array[int]:
	var keyed: Array = []
	for k in want.size():
		var info := CRules.build_info(st, f, r, want[k])
		if not info.has("why"):
			keyed.append([int(info["cost"]), k, want[k]])
	keyed.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out: Array[int] = []
	for e in keyed:
		out.append(int(e[2]))
	return out


static func _wants_chain(mix: Dictionary, c: int) -> bool:
	for line in mix:
		if int(CData.LINE_CHAIN[line]) == c:
			return true
	return false


# -------------------------------------------------------------- recruit ---

## moves (version 6): the faction's planned moves (_move_grid), so each
## recruit goes into an army that holds (_recruit_order).
static func _recruit(st: Dictionary, f: int, moves: Array = []) -> void:
	var fs: Dictionary = st["factions"][f]
	var inc := int(CRules.income(st, f)["total"])
	var kn := CP.of(st, f)
	var share := kn[CP.UPKEEP_SHARE] * _aggr(st) / 100
	if not wars(st, f).is_empty():
		share += kn[CP.WAR_SHARE]
	# Money in the bank buys more army (a war chest of several turns'
	# income is spent down over time).
	if inc > 0:
		share += clampi(int(fs["treasury"]) * kn[CP.CHEST_SHARE] / inc, 0, kn[CP.CHEST_SHARE_MAX])
	var cap := inc * share / 100
	# Mistake: recruiting past the income this turn (the debt rules follow).
	if inc > 0 and _mistake(st, f, kn, CP.M_OVER_RECRUIT):
		cap = maxi(cap, inc * kn[CP.OVER_RECRUIT_PCT] / 100)
	var up := CRules.upkeep(st, f)
	var mix: Dictionary = CData.FACTIONS[f]["mix"]
	if no_beasts:
		# (Test switch: the mix without the BEAST_LINES.)
		mix = mix.duplicate()
		for bl in BEAST_LINES:
			mix.erase(bl)
	elif CData.no_generals:
		mix = mix.duplicate()
		mix.erase("general")  # (test switch: no generals)
	if CData.no_dogs and mix.has("dogs"):
		mix = mix.duplicate()
		mix.erase("dogs")  # (test switch: war dogs at mix weight 0)
	if CData.no_light_art and (mix.has("light_art") or mix.has("belly_bow")):
		mix = mix.duplicate()
		mix.erase("light_art")  # (test switch: scorpions and gastraphetes at mix weight 0)
		mix.erase("belly_bow")
	if kn[CP.SK_COUNTER_MIX] > 0:
		mix = _counter_mix(st, f, mix, kn)
	# Where to recruit: regions with armies or on the frontier, richest
	# military buildings first.
	var regions := CState.regions_of(st, f)
	var scored: Array = []
	for r in regions:
		if not CState.battle_at(st, r).is_empty():
			continue
		var sc := 0
		for c in [CData.BARRACKS, CData.STABLES, CData.RANGE, CData.WORKSHOP]:
			sc += CState.building(st, r, c) * kn[CP.RECRUIT_BUILDING_W]
		if sc == 0:
			continue
		sc += threat(st, f, r) / kn[CP.RECRUIT_THREAT_DIV] + (kn[CP.RECRUIT_FRONTIER_W] if _frontier(st, f, r) else 0)
		scored.append([sc, r])
	scored.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	if kn[CP.GUN_MIX] > 0 and not no_buildup and faces_walls(st, f):
		# (docs/AI.md 76) The siege train: the first gun line a centre of ours can raise gets GUN_MIX in the mix.
		var gl := _gun_line(st, f, scored)
		if gl != "" and int(mix.get(gl, 0)) < kn[CP.GUN_MIX]:
			mix = mix.duplicate()
			mix[gl] = kn[CP.GUN_MIX]
	var fund := _fund(st, f, kn, inc)  # (docs/AI.md 76) the build-up's Workshop step saved for
	var marching := {}  # version 6: army id -> 1, planned to march this turn
	if CState.grid_on(st):
		for mv in moves:
			if int(mv[2]) == f:
				marching[int(mv[0])] = 1
	# The siege guns (docs/AI.md 75): an army marching on a walls-2+ town first takes its batteries.
	if (kn[CP.SIEGE_GUNS] > 0 or kn[CP.SIEGE_GUNS3] > 0) and CState.grid_on(st) and not no_buildup:
		up = _siege_guns(st, f, moves, marching, kn, up, cap)
	# The wagon (docs/AI.md 23): an army holding this turn with WAGON_MIN
	# missile / artillery units and none gets one (the best tier the
	# buildings allow) at a recruiting centre with a Workshop it stands at.
	if kn[CP.WAGON_MIN] > 0 and CState.grid_on(st) and not no_buildup:
		for a in CState.armies_of(st, f):
			var id := int(a["id"])
			if int(a["busy"]) != 0 or marching.has(id) or _has_wagon(a) or _missiles(a) < kn[CP.WAGON_MIN]:
				continue
			if kn[CP.AMPHIB_BAND] != 0 and CRules.amphibious(st, a):
				continue  # (a band stays amphibious)
			for e in scored:
				var r: int = e[1]
				var key := _best_type(st, f, r, "siege") if CState.building(st, r, CData.WORKSHOP) > 0 else ""
				if key != "" and UT.stat(UT.index_of(key), "wagon") < 0:
					key = ""  # (native siege: the Miskito's siege line is the torch raiders, raised by the mix)
				if key == "" or CRules.army_recruit_check(st, f, r, id, key) != "":
					continue
				var ty := UT.index_of(key)
				if up + CState.upkeep_of(ty) <= cap \
						and int(fs["treasury"]) - UT.price_of(ty) >= _reserve(st, f) / kn[CP.RECRUIT_RESERVE_DIV] + fund \
						and CRules.apply_order(st, f, {"t": "recruit", "r": r, "unit": key, "army": id}) == "":
					up += CState.upkeep_of(ty)
				break
	# (docs/AI.md 37) The mix lines some recruiting centre can raise now
	# ({}: every line, as before).
	var live := {}
	if kn[CP.MIX_LIVE] != 0 and CData.AI_LIVE_MIX != 0:
		live = _live_lines(st, f, mix, scored)
	var guard := 0
	var raised := {}  # region -> 1 / 0: a band (amphibious) / other recruits there this turn without an army named (_recruit_order)
	for e in scored:
		var r: int = e[1]
		while guard < kn[CP.RECRUIT_MAX]:
			guard += 1
			var line := _next_line(st, f, mix, live)
			var lean := kn[CP.RECRUIT_LEAN_PCT]
			if lean > 0 and CState.rand(st, 100) < lean:
				line = _most_line(st, f, mix)  # more of what it already has
			var key := _mix_type(st, f, r, line, kn)
			var rr := r  # (where it is raised)
			if key == "" and kn[CP.BU_RANGE] > 0 and not no_buildup:
				# The build-up: a line r lacks the building for is raised at
				# the next recruiting centre that has it (the Workshop's
				# engines, the Range 2's gastraphetes).
				for e2 in scored:
					key = _mix_type(st, f, int(e2[1]), line, kn)
					if key != "":
						rr = int(e2[1])
						break
			if key == "":
				key = _any_type(st, f, r)
			if key == "":
				break
			var ty := UT.index_of(key)
			if up + CState.upkeep_of(ty) > cap:
				return
			if int(fs["treasury"]) - CRules.unit_price(st, f, rr, key) < _reserve(st, f) / kn[CP.RECRUIT_RESERVE_DIV] + fund:
				return
			var o := _recruit_order(st, f, rr, key, marching, moves, kn, raised)
			if o.is_empty() or CRules.apply_order(st, f, o) != "":
				break
			up += CState.upkeep_of(ty)


## (docs/AI.md 76) The first GUN_LINES line of f's roster that a recruiting centre of `scored` has the buildings for
## (some tier; a treaty line only with its treaty), "" none.
static func _gun_line(st: Dictionary, f: int, scored: Array) -> String:
	for line in GUN_LINES:
		if CDip.line_why(st, f, line) != "":
			continue
		for tier in [1, 2, 3]:
			var key := CState.roster_type(f, line, tier)
			if key == "" or not _wall_gun(UT.index_of(key)):
				continue
			for e in scored:
				if _has_buildings(st, int(e[1]), key):
					return line
	return ""


## The wall-breaking artillery lines, the first the faction's roster and the centre's buildings allow is taken.
const GUN_LINES: Array[String] = ["stone", "mortar", "field_gun", "naval_gun"]


## The siege guns faction f wants against town t (CP.SIEGE_GUNS / SIEGE_GUNS3 by its walls; 0: walls below 2, a
## breach standing, the knobs off).
static func siege_guns_want(st: Dictionary, f: int, t: int) -> int:
	var w := CState.walls(st, t)
	if w < 2 or CState.breach(st, t) > 0:
		return 0
	var kn := CP.of(st, f)
	return kn[CP.SIEGE_GUNS] if w == 2 else kn[CP.SIEGE_GUNS3]


## Wall-breaking artillery units among armies `arr` (a type of GUN_LINES' kinds: artillery, not a wagon, doing at
## least a stone's work to a wall: m_kind 2, or a flat gun of m_obj 300 or more).
static func gun_units(arr: Array) -> int:
	var n := 0
	for a in arr:
		for u in a["units"]:
			if _wall_gun(CState.unit_type(u)):
				n += 1
	return n


## Unit type ty is wall-breaking artillery (gun_units).
static func _wall_gun(ty: int) -> bool:
	return CBattle.wall_gun(ty)


## (docs/AI.md 75, CP.SIEGE_GUNS) Each army of f planned this turn to march on an enemy town that wants siege guns
## (siege_guns_want), in move order, standing at a settlement of ours with a Workshop, short of them: the best gun of
## GUN_LINES the centre allows is recruited into it, one at a time up to the want, within the upkeep cap and the
## recruiting reserve; if any is, its march is taken back (the mustering rule: it marches next turn). Returns the upkeep.
static func _siege_guns(st: Dictionary, f: int, moves: Array, marching: Dictionary, kn: PackedInt32Array, up: int,
		cap: int) -> int:
	var fs: Dictionary = st["factions"][f]
	for k in range(moves.size() - 1, -1, -1):
		var mv: Array = moves[k]
		if int(mv[2]) != f or (int(mv[3]) != CData.MODE_SIEGE and int(mv[3]) != CData.MODE_ASSAULT):
			continue
		var t := CGrid.site_region(int(mv[1]))
		if t < 0 or CState.owner(st, t) == f or not CState.at_war(st, f, CState.owner(st, t)):
			continue
		var want := siege_guns_want(st, f, t)
		if want <= 0:
			continue
		var id := int(mv[0])
		var a := CState.army(st, id)
		if a.is_empty() or int(a["busy"]) != 0:
			continue
		var have := gun_units([a])
		var r := CChars.city_of(st, a)
		if have >= want or r < 0 or CState.owner(st, r) != f or CState.building(st, r, CData.WORKSHOP) <= 0 \
				or not CState.battle_at(st, r).is_empty():
			continue
		var took := 0
		while have + took < want:
			var key := ""
			for line in GUN_LINES:
				key = _best_type(st, f, r, line)
				if key != "" and CRules.army_recruit_check(st, f, r, id, key) == "":
					break
				key = ""
			if key == "":
				break
			var ty := UT.index_of(key)
			if up + CState.upkeep_of(ty) > cap \
					or int(fs["treasury"]) - CRules.unit_price(st, f, r, key) < _reserve(st, f) / kn[CP.RECRUIT_RESERVE_DIV]:
				break
			if CRules.apply_order(st, f, {"t": "recruit", "r": r, "unit": key, "army": id}) != "":
				break
			up += CState.upkeep_of(ty)
			took += 1
		if took > 0:
			CP.count(CP.C_SIEGE_GUNS, f)
			moves.remove_at(k)
			marching.erase(id)
	return up


## Heroes and agents (CP.CHAR_HERO / CHAR_DIPLOMAT): characters waiting in a
## city join an army standing there; each army of at least CHAR_HERO units
## at a city with Barracks 2 and no hero gets one (the kind of its main arm)
## and, at Skilled, the strongest army a diplomat from a Market 1, when the
## money stays above the recruiting reserve. Never an assassin.
static func _characters(st: Dictionary, f: int, moves: Array) -> void:
	var kn := CP.of(st, f)
	if kn[CP.CHAR_HERO] <= 0 and kn[CP.CHAR_DIPLOMAT] <= 0 and not st.has("chars"):
		return
	var marching := {}
	for mv in moves:
		if int(mv[2]) == f:
			marching[int(mv[0])] = 1
	var mine := CState.armies_of(st, f)
	# Waiting characters go to an army at their city with the slot free.
	for c in CChars.all(st).duplicate():
		if int(c["f"]) != f or int(c["army"]) >= 0:
			continue
		for a in mine:
			if CChars.attach_check(st, f, int(c["id"]), int(a["id"])) == "":
				CRules.apply_order(st, f, {"t": "attach", "id": int(c["id"]), "army": int(a["id"])})
				break
	var floor_gold := _reserve(st, f) / kn[CP.RECRUIT_RESERVE_DIV]
	if kn[CP.CHAR_HERO] > 0:
		for a in mine:
			if int(a["busy"]) != 0 or CState.unit_count(a) < kn[CP.CHAR_HERO] or marching.has(int(a["id"])):
				continue
			if CChars.slot_taken(st, int(a["id"]), CChars.SLOT_HERO):
				continue
			var kind := _hero_kind_of(f, a)
			if kind != "" and _aura_serves(a, kind, kn[CP.CHAR_AURA_PCT]):
				_raise_char(st, f, a, kind, floor_gold)
	if kn[CP.CHAR_DIPLOMAT] > 0 and not mine.is_empty():
		var main: Dictionary = mine[0]
		for a in mine:
			if CState.strength(a) > CState.strength(main):
				main = a
		if int(main["busy"]) == 0 and not marching.has(int(main["id"])) \
				and not CChars.slot_taken(st, int(main["id"]), CChars.SLOT_DIPLOMAT):
			var dk := "missionary" if CData.pack == "west" else "diplomat"
			if CChars.allowed(dk, f):
				_raise_char(st, f, main, dk, floor_gold)


## The hero kind faction f raises for army a (docs/AI.md 38): in the West the faction's own (a sea captain for
## the coast nations and the Brethren, a shaman for the natives; the Spanish have none, "" raises nothing), else
## the arm of the most men (_hero_kind).
static func _hero_kind_of(f: int, a: Dictionary) -> String:
	if CData.pack != "west":
		return _hero_kind(a)
	for k in ["sea_captain", "shaman"]:
		if CChars.allowed(k, f):
			return k
	return ""


## True when hero `kind` is worth raising for army a (docs/AI.md 39): his row lists no au_roles (his aura serves
## every unit: Rome's heroes), pct is 0, or the units his aura serves (UT.row_named) are at least pct % of a's units.
static func _aura_serves(a: Dictionary, kind: String, pct: int) -> bool:
	var ty := UT.index_of(kind)
	if pct <= 0 or ty < 0:
		return true
	var roles: Array = UT.TYPES[ty].get("au_roles", [])
	if roles.is_empty():
		return true
	var n := 0
	for u in a["units"]:
		if UT.row_named(roles, CState.unit_type(u)):
			n += 1
	return n * 100 >= pct * (a["units"] as Array).size()


## The hero kind for army a: the arm with the most men (foot on a tie).
static func _hero_kind(a: Dictionary) -> String:
	var n := [0, 0, 0]  # foot, cavalry, missile ... then engines
	var eng := 0
	for u in a["units"]:
		var c := UT.cls(CState.unit_type(u))
		if c == UT.CLS_CAV:
			n[1] += int(u["n"])
		elif c == UT.CLS_MISSILE:
			n[2] += int(u["n"])
		elif c == UT.CLS_ART:
			eng += int(u["n"]) * 4
		else:
			n[0] += int(u["n"])
	var best := 0
	for k in 3:
		if n[k] > n[best]:
			best = k
	if eng > n[best]:
		return "hero_siege"
	return ["hero_foot", "hero_cav", "hero_missile"][best]


static func _raise_char(st: Dictionary, f: int, a: Dictionary, kind: String, floor_gold: int) -> void:
	if not CChars.available(kind):
		return
	if int(st["factions"][f]["treasury"]) - CChars.price_of(kind) < floor_gold:
		return
	var r := CChars.city_of(st, a)
	if r < 0:
		return
	CRules.apply_order(st, f, {"t": "recruit_char", "kind": kind, "r": r, "army": int(a["id"])})


## The recruit order for unit key in region r. Formats 1-5: the old form.
## Version 6 (the mustering rule: an army taking recruits cannot march this
## turn): into the first army of ours on or next to the settlement, with
## room, that is not planned to march (a garrison, an army parked there);
## else, when every such army marches, into one of at most
## RECRUIT_HOLD_UNITS units marching within our lands (its march is taken
## back: it stays and fills up), else the recruits raise a new army ("new":
## 1); with no army there at all, the old form (it joins no army now).
## marching: army id -> 1 (updated); moves: the planned moves (updated).
static func _recruit_order(st: Dictionary, f: int, r: int, key: String, marching: Dictionary, moves: Array,
		kn: PackedInt32Array, raised: Dictionary = {}) -> Dictionary:
	var o := {"t": "recruit", "r": r, "unit": key}
	if not CState.grid_on(st):
		return o
	var site := CGrid.site(r)
	var hold := -1
	var small := -1
	var any_march := false
	# (docs/AI.md 34) The band: an amphibious recruit joins only an amphibious
	# army, others never one; a band raised this turn ("new") keeps the
	# region's unnamed recruits apart ({}: not this turn).
	var band := kn[CP.AMPHIB_BAND] != 0 and CData.ships_on()
	var wet := band and UT.stat(UT.index_of(key), "amphib") != 0
	var skipped := false
	for a in st["armies"]:
		if int(a["f"]) != f or int(a["busy"]) != 0 or CGrid.cheb(CState.cell(a), site) > 1:
			continue
		if band and CRules.amphibious(st, a) != wet:
			skipped = true
			continue
		var id := int(a["id"])
		if CRules.army_recruit_check(st, f, r, id, key) != "":
			continue
		if not marching.has(id):
			hold = id
			break
		any_march = true
		if small < 0 and CState.unit_count(a) + CRules.queued_into(st, id) <= kn[CP.RECRUIT_HOLD_UNITS] \
				and _home_march(st, f, moves, id):
			small = id
	if hold < 0 and small >= 0:
		hold = small
		marching.erase(small)
		for k in range(moves.size() - 1, -1, -1):
			if int(moves[k][0]) == small:
				moves.remove_at(k)
	if hold >= 0:
		o["army"] = hold
	elif any_march or (band and (wet or skipped)):
		o["new"] = 1
	if band and hold < 0:
		var k := 1 if wet else 0
		if raised.has(r) and int(raised[r]) != k:
			return {}
		raised[r] = k
	return o


## Army id's planned move is a march within friendly lands (to a cell, not
## after an enemy army): taking it back costs no attack.
static func _home_march(st: Dictionary, f: int, moves: Array, id: int) -> bool:
	for mv in moves:
		if int(mv[0]) != id:
			continue
		var r := CGrid.region(int(mv[1]))
		if int(mv[1]) < 0 or r < 0 or ((mv as Array).size() > 5 and int(mv[5]) >= 0):
			return false
		if not CState.friendly(st, f, CState.owner(st, r)):
			return false
	return true


## The lines of `mix` (line -> 1) some recruiting centre of `scored`
## ([score, region]) has the buildings for, any tier of faction f's roster
## (docs/AI.md 37). Every line when none is (the old pick stands).
static func _live_lines(st: Dictionary, f: int, mix: Dictionary, scored: Array) -> Dictionary:
	var live := {}
	for line in CData.LINE_ORDER:
		if not mix.has(line):
			continue
		var ok := false
		if CDip.line_why(st, f, line) != "":
			continue  # (format 10) a treaty line the faction cannot raise now
		for tier in [1, 2, 3]:
			var key := CState.roster_type(f, line, tier)
			if key == "":
				continue
			for e in scored:
				if _has_buildings(st, int(e[1]), key):
					ok = true
					break
			if ok:
				break
		if ok:
			live[line] = 1
	return live


## Region r has every building unit `key` needs (CRules.needs, UNIT_NEEDS).
static func _has_buildings(st: Dictionary, r: int, key: String) -> bool:
	var nd := CRules.needs(key)
	if CState.building(st, r, int(nd[0])) < int(nd[1]):
		return false
	for nd2 in CData.UNIT_NEEDS.get(key, []):
		if CState.building(st, r, int(nd2[0])) < int(nd2[1]):
			return false
	return true


## The line furthest below its share of the preferred mix; with `live`
## (line -> 1, not empty) only among those lines.
static func _next_line(st: Dictionary, f: int, mix: Dictionary, live: Dictionary = {}) -> String:
	var have := {}
	var total := 0
	for a in CState.armies_of(st, f):
		for u in a["units"]:
			var line := UT.line_of(CState.unit_type(u))
			have[line] = int(have.get(line, 0)) + 1
			total += 1
	for rs in st["regions"]:
		if int(rs["owner"]) == f:
			for k in rs["queue"]:
				var line := UT.line_of(UT.index_of(str(k)))
				have[line] = int(have.get(line, 0)) + 1
				total += 1
	var best := ""
	var best_gap := -100000
	for line in CData.LINE_ORDER:
		if not mix.has(line) or (not live.is_empty() and not live.has(line)):
			continue
		var gap := int(mix[line]) * (total + 1) - int(have.get(line, 0)) * 100
		if gap > best_gap:
			best_gap = gap
			best = line
	return best


## The line of the preferred mix that faction f's armies hold most units of
## (ties: CData.LINE_ORDER).
static func _most_line(st: Dictionary, f: int, mix: Dictionary) -> String:
	var have := {}
	for a in CState.armies_of(st, f):
		for u in a["units"]:
			var line := UT.line_of(CState.unit_type(u))
			have[line] = int(have.get(line, 0)) + 1
	var best := ""
	var best_n := -1
	for line in CData.LINE_ORDER:
		if mix.has(line) and int(have.get(line, 0)) > best_n:
			best_n = int(have.get(line, 0))
			best = line
	return best


static func _best_type(st: Dictionary, f: int, r: int, line: String) -> String:
	for tier in [3, 2, 1]:
		var key := CState.roster_type(f, line, tier)
		if key != "" and CRules.recruit_check(st, f, r, key) == "":
			return key
	return ""


## The type of `line` the mix recruiting raises in r (docs/AI.md 34): the
## best tier r allows, but a line's specialist (CData.AI_SPECIALISTS) only
## while faction f holds fewer than SPECIALIST_PCT % of the line's units as
## that specialist; else the best tier below it r allows (the line's main
## unit). Rome has no specialists: _best_type.
static func _mix_type(st: Dictionary, f: int, r: int, line: String, kn: PackedInt32Array) -> String:
	var key := _best_type(st, f, r, line)
	if key == "" or kn[CP.SPECIALIST_PCT] >= 100 or not CData.AI_SPECIALISTS.has(key):
		return key
	var main := ""
	var ro: Array = CData.roster(f).get(line, [])
	for tier in range(ro.find(key), 0, -1):
		var k2 := CState.roster_type(f, line, tier)
		if k2 != "" and not CData.AI_SPECIALISTS.has(k2) and CRules.recruit_check(st, f, r, k2) == "":
			main = k2
			break
	if main == "":
		return key
	var n_line := 0
	var n_spec := 0
	for a in CState.armies_of(st, f):
		for u in a["units"]:
			var ty := CState.unit_type(u)
			if UT.line_of(ty) == line:
				n_line += 1
				if str(u["t"]) == key:
					n_spec += 1
	for rs in st["regions"]:
		if int(rs["owner"]) == f:
			for k in rs["queue"]:
				if UT.line_of(UT.index_of(str(k))) == line:
					n_line += 1
					if str(k) == key:
						n_spec += 1
	if n_spec * 100 < kn[CP.SPECIALIST_PCT] * (n_line + 1):
		return key
	return main


static func _any_type(st: Dictionary, f: int, r: int) -> String:
	for o in CRules.recruit_options(st, f, r):
		var oty := UT.index_of(str(o["t"]))
		if o["ok"] and UT.cls(oty) != UT.CLS_ART and UT.stat(oty, "wagon") < 0 \
				and not BEAST_LINES.has(UT.line_of(oty)):
			return str(o["t"])  # (the BEAST_LINES only by the faction's mix)
	return ""


# ----------------------------------------------------------------- move ---

static func _frontier(st: Dictionary, f: int, r: int) -> bool:
	for e in CData.adjacent(r):
		if CState.at_war(st, f, CState.owner(st, int(e[0]))):
			return true
	return false


## Defence a target region offers against faction f: its own defence plus
## half the hostile armies next to it (they may reinforce).
static func target_defence(st: Dictionary, f: int, t: int) -> int:
	var d := defence(st, t)
	var o := CState.owner(st, t)
	for e in CData.adjacent(t):
		if int(e[1]) != 0:
			continue
		for a in CState.armies_in(st, int(e[0])):
			if int(a["f"]) != f and CState.friendly(st, int(a["f"]), o) and o >= 0:
				d += CState.strength(a) / 2
	return d


## Distance to the frontier over friendly regions (multi-source BFS).
static func _frontier_dist(st: Dictionary, f: int) -> Array[int]:
	var nreg := CData.region_count()
	var dist: Array[int] = []
	dist.resize(nreg)
	dist.fill(999)
	var queue: Array[int] = []
	for r in nreg:
		if CState.friendly(st, f, CState.owner(st, r)) and _frontier(st, f, r):
			dist[r] = 0
			queue.append(r)
	var qi := 0
	while qi < queue.size():
		var r := queue[qi]
		qi += 1
		for e in CData.adjacent(r):
			var n := int(e[0])
			if dist[n] > dist[r] + 1 and CState.friendly(st, f, CState.owner(st, n)):
				dist[n] = dist[r] + 1
				queue.append(n)
	return dist


static func _move(st: Dictionary, f: int) -> void:
	if CState.sieges_on(st):
		_move_sieges(st, f)
		return
	var kn := CP.of(st, f)
	var ratio := kn[CP.ATTACK_RATIO] * 100 / _aggr(st)
	var nreg := CData.region_count()
	var dist := _frontier_dist(st, f)
	# Attack plans: for each hostile region next to our armies, the armies
	# that could reach it this turn.
	var targets: Array = []
	for t in nreg:
		var o := CState.owner(st, t)
		if not CState.at_war(st, f, o) or not CState.battle_at(st, t).is_empty() or _shield(st, f, t):
			continue
		var reach: Array = []
		var power := 0
		for a in CState.armies_of(st, f):
			if int(a["busy"]) != 0 or int(a["moved"]) != 0:
				continue
			if CData.link(int(a["r"]), t) >= 0:
				reach.append(a)
				power += CState.strength(a)
		if reach.is_empty():
			continue
		var d := maxi(target_defence(st, f, t), 1)
		var val := region_value(st, t, f)
		if o >= 0 and CState.is_human(st, o):
			val = val * kn[CP.HUMAN_VALUE_PCT] / 100
		targets.append({"t": t, "def": d, "power": power, "reach": reach, "score": val * 1000 / d})
	targets.sort_custom(func(a, b): return a["score"] > b["score"] or (a["score"] == b["score"] and a["t"] < b["t"]))
	for tg in targets:
		if int(tg["power"]) * 100 < int(tg["def"]) * ratio:
			continue
		# Commit armies (strongest first) until the ratio is met, leaving
		# threatened home regions defended.
		var reach: Array = tg["reach"]
		reach.sort_custom(func(a, b): return CState.strength(a) > CState.strength(b) \
			or (CState.strength(a) == CState.strength(b) and int(a["id"]) < int(b["id"])))
		var sent := 0
		var go: Array = []
		for a in reach:
			if int(a["moved"]) != 0 or int(a["busy"]) != 0:
				continue
			if _must_hold(st, f, a):
				continue
			go.append(a)
			sent += CState.strength(a)
			if sent * 100 >= int(tg["def"]) * ratio * kn[CP.COMMIT_PCT] / 100:
				break
		if sent * 100 < int(tg["def"]) * ratio:
			continue
		for a in go:
			CRules.execute_move(st, a, int(tg["t"]))
	# Remaining armies: gather towards the frontier.
	for a in CState.armies_of(st, f):
		if int(a["moved"]) != 0 or int(a["busy"]) != 0:
			continue
		var r := int(a["r"])
		if dist[r] == 0 or _must_hold(st, f, a):
			continue
		var best := -1
		for e in CData.adjacent(r):
			var n := int(e[0])
			if dist[n] < dist[r] and (best < 0 or dist[n] < dist[best]):
				if CRules.can_move(st, a, n) == "":
					best = n
		if best >= 0:
			CRules.execute_move(st, a, best)


# ---------------------------------------------------------------- sieges ---

## The move step with sieges (state version 4).
static func _move_sieges(st: Dictionary, f: int) -> void:
	var kn := CP.of(st, f)
	var ratio := kn[CP.ATTACK_RATIO] * 100 / _aggr(st)
	var nreg := CData.region_count()
	var dist := _frontier_dist(st, f)
	_sieges(st, f, ratio)
	# Attack plans, as in _move(); regions under siege are handled above.
	var targets: Array = []
	for t in nreg:
		var o := CState.owner(st, t)
		if not CState.at_war(st, f, o) or not CState.battle_at(st, t).is_empty() or not CState.siege_at(st, t).is_empty() \
				or _shield(st, f, t):
			continue
		var reach: Array = []
		var power := 0
		for a in CState.armies_of(st, f):
			if _free(st, a) and CData.link(int(a["r"]), t) >= 0:
				reach.append(a)
				power += CState.strength(a)
		if reach.is_empty():
			continue
		var d := maxi(target_defence(st, f, t), 1)
		var val := region_value(st, t, f)
		if o >= 0 and CState.is_human(st, o):
			val = val * kn[CP.HUMAN_VALUE_PCT] / 100
		targets.append({"t": t, "def": d, "power": power, "reach": reach, "score": val * 1000 / d})
	targets.sort_custom(func(a, b): return a["score"] > b["score"] or (a["score"] == b["score"] and a["t"] < b["t"]))
	for tg in targets:
		var t := int(tg["t"])
		var d := int(tg["def"])
		if int(tg["power"]) * 100 < d * ratio * kn[CP.SIEGE_RATIO_PCT] / 100:
			continue
		var reach: Array = tg["reach"]
		reach.sort_custom(func(a, b): return CState.strength(a) > CState.strength(b) \
			or (CState.strength(a) == CState.strength(b) and int(a["id"]) < int(b["id"])))
		var sent := 0
		var go: Array = []
		var assault := int(tg["power"]) * 100 >= d * ratio
		for a in reach:
			if not _free(st, a) or _must_hold(st, f, a):
				continue
			go.append(a)
			sent += CState.strength(a)
			if assault and sent * 100 >= d * ratio * kn[CP.COMMIT_PCT] / 100:
				break
		if go.is_empty():
			continue
		var mode := CData.MODE_ASSAULT
		if sent * 100 < d * ratio:
			# Not enough to storm it: lay siege if another army can join
			# within two turns, else leave it.
			if sent * 100 < d * ratio * kn[CP.SIEGE_RATIO_PCT] / 100 or not _support_near(st, f, t, go):
				continue
			mode = CData.MODE_SIEGE
		for a in go:
			CRules.execute_move(st, a, t, mode)
	# Remaining armies: gather towards the frontier (never into one of our
	# besieged cities: that is a relief, decided above).
	for a in CState.armies_of(st, f):
		if not _free(st, a):
			continue
		var r := int(a["r"])
		if dist[r] == 0 or _must_hold(st, f, a):
			continue
		var best := -1
		for e in CData.adjacent(r):
			var n := int(e[0])
			if dist[n] < dist[r] and (best < 0 or dist[n] < dist[best]):
				if CRules.can_move(st, a, n) == "" and CState.siege_at(st, n).is_empty():
					best = n
		if best >= 0:
			CRules.execute_move(st, a, best)


## An army free to act: not in a battle, not moved, not in a siege.
static func _free(st: Dictionary, a: Dictionary) -> bool:
	return int(a["busy"]) == 0 and int(a["moved"]) == 0 and CRules.siege_role(st, a) == 0


## Another army of f (not in `go`) can reach a region next to t through
## friendly land within two turns.
static func _support_near(st: Dictionary, f: int, t: int, go: Array) -> bool:
	var ids: Array = []
	for a in go:
		ids.append(int(a["id"]))
	for a in CState.armies_of(st, f):
		if ids.has(int(a["id"])) or int(a["busy"]) != 0 or CRules.siege_role(st, a) != 0:
			continue
		var r := int(a["r"])
		if CData.link(r, t) >= 0:
			return true
		for e in CData.adjacent(r):
			var n := int(e[0])
			if CData.link(n, t) >= 0 and CState.friendly(st, f, CState.owner(st, n)):
				return true
	return false


## Strength of the armies of region r's owner's side next to r (a relief).
static func _relief_near(st: Dictionary, f: int, r: int) -> Array:
	var o := CState.owner(st, r)
	var out: Array = []
	if o < 0:
		return out
	for e in CData.adjacent(r):
		for a in CState.armies_in(st, int(e[0])):
			if CState.friendly(st, int(a["f"]), o) and CState.at_war(st, f, int(a["f"])) \
					and CRules.siege_role(st, a) == 0:
				out.append(a)
	return out


static func _sum(list: Array) -> int:
	var s := 0
	for a in list:
		s += CState.strength(a)
	return s


## Sieges for AI faction f: its own (join, assault, lift or maintain) and
## its besieged cities (sally or relieve).
static func _sieges(st: Dictionary, f: int, ratio: int) -> void:
	for sg in (st["sieges"] as Array).duplicate():
		var r := int(sg["r"])
		if CState.siege_at(st, r).is_empty() or not CState.battle_at(st, r).is_empty():
			continue
		var o := CState.owner(st, r)
		if int(sg["f"]) == f:
			_own_siege(st, f, sg, ratio)
		elif o == f:
			_besieged(st, f, r, ratio)


static func _own_siege(st: Dictionary, f: int, sg: Dictionary, ratio: int) -> void:
	var r := int(sg["r"])
	var kn := CP.of(st, f)
	# Free armies next to the siege join it.
	for a in CState.armies_of(st, f):
		if _free(st, a) and CData.link(int(a["r"]), r) >= 0 and not _must_hold(st, f, a) \
				and CRules.can_move(st, a, r) == "":
			CRules.execute_move(st, a, r, CData.MODE_SIEGE)
	var bs := CRules.besiegers(st, r)
	if bs.is_empty():
		return
	var od := CBattle.odds(st, bs, CRules.besieged_armies(st, r), r, true)
	var relief := _relief_near(st, f, r)
	var starving := int(sg["supply"]) <= 0
	if int(od["att"]) * 100 >= int(od["def"]) * ratio or (starving and not relief.is_empty()):
		CRules.order_assault(st, f, r)
		return
	if not relief.is_empty() and _sum(relief) > _sum(bs):
		# A stronger army comes to relieve it: odds of that field battle
		# (relief, garrison and armies inside against us).
		var all := relief + CRules.besieged_armies(st, r)
		var ro := CBattle.odds(st, all, bs, r, false, 0)
		if int(ro["win"]) >= kn[CP.LIFT_WIN]:
			_lift(st, f, sg)
			return
	if int(sg["held"]) >= CState.siege_supply(st, r) + kn[CP.SIEGE_PATIENCE]:
		if int(od["win"]) >= kn[CP.SIEGE_ASSAULT_WIN]:
			if int(od["win"]) < 50:
				CP.count(CP.C_BAD_ODDS, f)
			CRules.order_assault(st, f, r)
		else:
			_lift(st, f, sg)


## Lift a siege: every besieging army of f goes back where it came from (or
## to any friendly neighbour).
static func _lift(st: Dictionary, f: int, sg: Dictionary) -> void:
	var r := int(sg["r"])
	for a in CRules.besiegers(st, r):
		if int(a["f"]) != f or int(a["busy"]) != 0 or int(a["moved"]) != 0:
			continue
		var dest := -1
		var o := CRules._siege_origin(sg, int(a["id"]))
		if o >= 0 and CState.friendly(st, f, CState.owner(st, o)) and CState.siege_at(st, o).is_empty() \
				and CRules.can_move(st, a, o) == "":
			dest = o
		if dest < 0:
			for e in CData.adjacent(r):
				var n := int(e[0])
				if CState.friendly(st, f, CState.owner(st, n)) and CState.siege_at(st, n).is_empty() \
						and CRules.can_move(st, a, n) == "":
					dest = n
					break
		if dest >= 0:
			CRules.execute_move(st, a, dest, CData.MODE_SIEGE)


## Our city r is besieged: sally when the garrison and the armies inside
## outnumber the besiegers by the ratio, else relieve it when the odds of
## the free armies next to it (with the garrison and armies inside) favour
## us.
static func _besieged(st: Dictionary, f: int, r: int, ratio: int) -> void:
	var bs := CRules.besiegers(st, r)
	var inside := CRules.besieged_armies(st, r)
	var so := CBattle.odds(st, inside, bs, r, false, 0)
	if int(so["att"]) * 100 >= int(so["def"]) * ratio:
		CRules.order_sally(st, f, r)
		return
	var rel: Array = []
	for a in CState.armies_of(st, f):
		if _free(st, a) and CData.link(int(a["r"]), r) >= 0 and CRules.can_move(st, a, r) == "":
			rel.append(a)
	if rel.is_empty():
		return
	var ro := CBattle.odds(st, rel + inside, bs, r, false, 0)
	if int(ro["win"]) >= CP.of(st, f)[CP.RELIEF_WIN]:
		for a in rel:
			CRules.execute_move(st, a, r, CData.MODE_SIEGE)



# ------------------------------------------------- free movement (v5) ---

## The move step with free movement (state version 5). Plans only: the
## moves go to `out` and run in rounds after every AI faction has planned.
##  1. sieges: ours (join with armies that reach it this turn, assault at
##     the ratio or when starving with a relief near, lift before a
##     stronger relief, patience) and our besieged cities (sally, relieve);
##  2. attacks: per target (best value per defence first) the armies that
##     reach it this turn assault at the ratio, lay siege at half of it
##     with support near; if the ratio needs armies a turn further away,
##     they gather on a friendly region next to it first (concentrate);
##  3. armies idle IDLE_TURNS turns take a target with IDLE_WIN % odds;
##  4. one raid a turn into a rich enemy region with no field army in it;
##  5. screens: a free army that can match a threat to one of our cities
##     marches there and stands in the field (it intercepts);
##  6. the rest march towards the frontier (multi-hop);
##  7. stance: armies staying in our regions shelter inside the walls when
##     the enemy within a turn's march is much stronger, else take the field.
static func _move_free(st: Dictionary, f: int, out: Array) -> void:
	var kn := CP.of(st, f)
	var ratio := kn[CP.ATTACK_RATIO] * 100 / _aggr(st)
	var nreg := CData.region_count()
	var ok := _passable(st, f)
	var rcs := {}
	var free: Array = []
	for a in CState.armies_of(st, f):
		if int(a["busy"]) != 0:
			continue
		a["dest"] = -1
		a["mode"] = CData.MODE_MARCH
		if int(a["moved"]) != 0 or CRules.siege_role(st, a) == 2:
			continue
		rcs[int(a["id"])] = _reach(st, a, ok)
		free.append(a)
	var cx := _context(st, f)
	var used := {}
	_sieges_free(st, f, ratio, free, rcs, used, out, cx)
	# Attack plans.
	var targets: Array = []
	for t in nreg:
		var o := CState.owner(st, t)
		if not CState.at_war(st, f, o) or not CState.battle_at(st, t).is_empty() or not CState.siege_at(st, t).is_empty():
			continue
		if CSea.spared(st, f, t) or _shield(st, f, t):
			continue  # (N2) pirates leave a port they sacked lately
		var now: Array = []
		var soon: Array = []
		for a in free:
			var id := int(a["id"])
			if used.has(id) or CRules.siege_role(st, a) != 0:
				continue
			var tt := int(rcs[id]["t"][t])
			if tt == 0:
				now.append(a)
			elif tt == 1:
				soon.append(a)
		if now.is_empty() and soon.is_empty():
			continue
		var d := maxi(target_defence(st, f, t), 1)
		var val := region_value(st, t, f)
		if o >= 0 and CState.is_human(st, o):
			val = val * kn[CP.HUMAN_VALUE_PCT] / 100
		targets.append({"t": t, "def": d, "now": now, "soon": soon, "score": val * 1000 / d})
	targets.sort_custom(func(x, y): return x["score"] > y["score"] or (x["score"] == y["score"] and x["t"] < y["t"]))
	for tg in targets:
		_attack(st, f, tg, ratio, rcs, used, out, cx)
	# Idle armies take a fair chance.
	for a in free:
		var id := int(a["id"])
		if used.has(id) or int(a.get("idle", 0)) < kn[CP.IDLE_TURNS] or CRules.siege_role(st, a) != 0 or _hold(cx, st, f, a):
			continue
		var best := -1
		var best_v := 0
		var best_win := 0
		for tg in targets:
			var t := int(tg["t"])
			if int(rcs[id]["t"][t]) != 0 or not CState.siege_at(st, t).is_empty() or not CState.battle_at(st, t).is_empty():
				continue
			var od := CBattle.odds(st, [a], _defenders(st, t), t, true)
			if int(od["win"]) >= kn[CP.IDLE_WIN] and region_value(st, t, f) > best_v:
				best_v = region_value(st, t, f)
				best = t
				best_win = int(od["win"])
		if best >= 0:
			used[id] = 1
			if best_win < 50:
				CP.count(CP.C_BAD_ODDS, f)
			out.append([id, best, f, CData.MODE_SIEGE, 0])
	_raid(st, f, free, rcs, used, out, cx)
	_screen(st, f, free, rcs, used, out, cx)
	# The rest march towards the frontier.
	var dist := _frontier_dist(st, f)
	for a in free:
		var id := int(a["id"])
		if used.has(id) or CRules.siege_role(st, a) != 0:
			continue
		var r := int(a["r"])
		if dist[r] == 0 or _hold(cx, st, f, a):
			continue
		var rc: Dictionary = rcs[id]
		var best := -1
		for n in nreg:
			if dist[n] != 0 or int(rc["t"][n]) >= CRules.INF or not CState.siege_at(st, n).is_empty() \
					or not CState.friendly(st, f, CState.owner(st, n)):
				continue
			if best < 0 or int(rc["t"][n]) < int(rc["t"][best]) \
					or (int(rc["t"][n]) == int(rc["t"][best]) and int(rc["m"][n]) > int(rc["m"][best])):
				best = n
		if best >= 0:
			used[id] = 1
			out.append([id, best, f, CData.MODE_MARCH, 0])
	_stances(st, f, used, cx)


## Regions faction f may enter (1) or not (0), for _reach.
static func _passable(st: Dictionary, f: int) -> Array[int]:
	var ok: Array[int] = []
	for r in CData.region_count():
		ok.append(1 if CRules.can_enter(st, f, r) == "" else 0)
	return ok


## CRules.reach with the faction's passability computed once.
static func _reach(st: Dictionary, a: Dictionary, ok: Array[int]) -> Dictionary:
	return CRules.reach(st, a, false, ok)


## Armies of region r's owner's side there (the defenders of its settlement).
static func _defenders(st: Dictionary, r: int) -> Array:
	var o := CState.owner(st, r)
	var out: Array = []
	if o < 0:
		return out
	for a in CState.armies_in(st, r):
		if CState.friendly(st, int(a["f"]), o):
			out.append(a)
	return out


static func _attack(st: Dictionary, f: int, tg: Dictionary, ratio: int, rcs: Dictionary, used: Dictionary, out: Array, cx: Dictionary) -> void:
	var t := int(tg["t"])
	var d := int(tg["def"])
	var kn := CP.of(st, f)
	var commit := d * ratio * kn[CP.COMMIT_PCT] / 100
	var now: Array = []
	var soon: Array = []
	for a in tg["now"]:
		if not used.has(int(a["id"])) and not _hold(cx, st, f, a):
			now.append(a)
	for a in tg["soon"]:
		if not used.has(int(a["id"])) and not _hold(cx, st, f, a):
			soon.append(a)
	var sm: Dictionary = cx["str"]
	var by_strength := func(x, y): return int(sm[int(x["id"])]) > int(sm[int(y["id"])]) \
		or (int(sm[int(x["id"])]) == int(sm[int(y["id"])]) and int(x["id"]) < int(y["id"]))
	now.sort_custom(by_strength)
	soon.sort_custom(by_strength)
	var p_now := 0
	var p_soon := 0
	for a in now:
		p_now += _str(cx, a)
	for a in soon:
		p_soon += _str(cx, a)
	if p_now * 100 >= d * ratio:
		var sent := 0
		var n_sent := 0
		for a in now:
			used[int(a["id"])] = 1
			out.append([int(a["id"]), t, f, CData.MODE_ASSAULT, 0])
			sent += _str(cx, a)
			n_sent += 1
			if sent * 100 >= commit:
				break
		if n_sent == 1 and not soon.is_empty():
			CP.count(CP.C_TRICKLED, f)
		return
	if p_now * 100 >= d * ratio * kn[CP.SIEGE_RATIO_PCT] / 100 and not now.is_empty() and (not soon.is_empty() or now.size() > 1):
		for a in now:
			used[int(a["id"])] = 1
			out.append([int(a["id"]), t, f, CData.MODE_SIEGE, 0])
		return
	if soon.is_empty() or (p_now + p_soon) * 100 < d * ratio:
		return
	# Concentrate: gather on our side of the border next to t, attack next turn.
	var stage := -1
	for e in CData.adjacent(t):
		var n := int(e[0])
		if int(e[1]) != 0 or not CState.friendly(st, f, CState.owner(st, n)) or not CState.siege_at(st, n).is_empty():
			continue
		if stage < 0:
			stage = n
	if stage < 0:
		return
	var sent2 := 0
	for a in now + soon:
		var id := int(a["id"])
		used[id] = 1
		if int(a["r"]) != stage and int(rcs[id]["t"][stage]) == 0:
			out.append([id, stage, f, CData.MODE_MARCH, 0])
		sent2 += _str(cx, a)
		if sent2 * 100 >= commit:
			break


## Version 5 sieges: ours and our besieged cities (see _sieges for the
## rules; armies reach by path this turn instead of being adjacent).
static func _sieges_free(st: Dictionary, f: int, ratio: int, free: Array, rcs: Dictionary, used: Dictionary, out: Array, cx: Dictionary) -> void:
	for sg in (st["sieges"] as Array).duplicate():
		var r := int(sg["r"])
		if CState.siege_at(st, r).is_empty() or not CState.battle_at(st, r).is_empty():
			continue
		var o := CState.owner(st, r)
		if int(sg["f"]) == f:
			var bs := CRules.besiegers(st, r)
			var join: Array = []
			for a in free:
				var id := int(a["id"])
				if not used.has(id) and CRules.siege_role(st, a) == 0 and int(rcs[id]["t"][r]) == 0 and not _hold(cx, st, f, a):
					join.append(a)
			var od := CBattle.odds(st, bs + join, CRules.besieged_armies(st, r), r, true)
			var relief := _relief_near(st, f, r)
			var starving := int(sg["supply"]) <= 0
			var storm := int(od["att"]) * 100 >= int(od["def"]) * ratio or (starving and not relief.is_empty())
			var kn := CP.of(st, f)
			var lift := false
			if not storm and not relief.is_empty() and _sum(relief) > _sum(bs + join):
				var ro := CBattle.odds(st, relief + CRules.besieged_armies(st, r), bs + join, r, false, 0)
				lift = int(ro["win"]) >= kn[CP.LIFT_WIN]
			if not storm and not lift and int(sg["held"]) >= CState.siege_supply(st, r) + kn[CP.SIEGE_PATIENCE]:
				storm = int(od["win"]) >= kn[CP.SIEGE_ASSAULT_WIN]
				lift = not storm
				if storm and int(od["win"]) < 50:
					CP.count(CP.C_BAD_ODDS, f)
			if lift:
				for a in bs:
					if int(a["f"]) != f or int(a["busy"]) != 0 or int(a["moved"]) != 0 or not rcs.has(int(a["id"])):
						continue
					var back := _way_home(st, f, a, sg, rcs[int(a["id"])])
					if back >= 0:
						used[int(a["id"])] = 1
						out.append([int(a["id"]), back, f, CData.MODE_MARCH, 0])
				continue
			for a in join:
				used[int(a["id"])] = 1
				out.append([int(a["id"]), r, f, CData.MODE_ASSAULT if storm else CData.MODE_SIEGE, 0])
			for a in bs:
				used[int(a["id"])] = 1
			if storm and join.is_empty():
				CRules.order_assault(st, f, r)
		elif o == f:
			var bs2 := CRules.besiegers(st, r)
			var inside := CRules.besieged_armies(st, r)
			var so := CBattle.odds(st, inside, bs2, r, false, 0)
			if int(so["att"]) * 100 >= int(so["def"]) * ratio:
				CRules.order_sally(st, f, r)
				continue
			var rel: Array = []
			for a in free:
				var id := int(a["id"])
				if not used.has(id) and CRules.siege_role(st, a) == 0 and int(rcs[id]["t"][r]) == 0:
					rel.append(a)
			if rel.is_empty():
				continue
			var ro2 := CBattle.odds(st, rel + inside, bs2, r, false, 0)
			if int(ro2["win"]) >= CP.of(st, f)[CP.RELIEF_WIN]:
				for a in rel:
					used[int(a["id"])] = 1
					out.append([int(a["id"]), r, f, CData.MODE_MARCH, 0])


## Where a besieger lifting a siege goes: where it came from if friendly,
## else the nearest friendly region it can reach (-1 none).
static func _way_home(st: Dictionary, f: int, a: Dictionary, sg: Dictionary, rc: Dictionary) -> int:
	var o := CRules._siege_origin(sg, int(a["id"]))
	if o >= 0 and CState.friendly(st, f, CState.owner(st, o)) and CState.siege_at(st, o).is_empty() \
			and int(rc["t"][o]) < CRules.INF:
		return o
	var best := -1
	for n in CData.region_count():
		if not CState.friendly(st, f, CState.owner(st, n)) or not CState.siege_at(st, n).is_empty() or int(rc["t"][n]) >= CRules.INF:
			continue
		if best < 0 or int(rc["t"][n]) < int(rc["t"][best]) or (int(rc["t"][n]) == int(rc["t"][best]) and int(rc["m"][n]) > int(rc["m"][best])):
			best = n
	return best


## What faction f's planning reads many times, computed once: per region
## "thr" the strength of the enemy (at war) armies that can reach it this
## turn, roughly (within their points' worth of land routes, or across one
## sea lane), "foe" 1 if an enemy army stands there in the field, "here" 1
## if any enemy army stands there; "str" strength per army id (ours and
## enemies), "hold" _must_hold per army id (filled on demand).
static func _context(st: Dictionary, f: int) -> Dictionary:
	var n := CData.region_count()
	var thr: Array[int] = []
	var foe: Array[int] = []
	var here: Array[int] = []
	thr.resize(n)
	foe.resize(n)
	here.resize(n)
	thr.fill(0)
	foe.fill(0)
	here.fill(0)
	var sm := {}
	for a in st["armies"]:
		var s := CState.strength(a)
		sm[int(a["id"])] = s
		if int(a["busy"]) != 0 or not CState.at_war(st, f, int(a["f"])):
			continue
		var ar := int(a["r"])
		here[ar] = 1
		if CState.stance(a) == CData.STANCE_FIELD:
			foe[ar] = 1
		for r in _near(ar, CState.max_mp(a) / CData.COST_OPEN):
			thr[r] += s
	return {"thr": thr, "foe": foe, "here": here, "str": sm, "hold": {}}


static var _near_memo := {}


## Regions within `hops` land routes of r, or across one sea lane (r too).
static func _near(r: int, hops: int) -> Array[int]:
	var key := r * 16 + hops
	if _near_memo.has(key):
		return _near_memo[key]
	var out: Array[int] = []
	for x in CData.region_count():
		if x == r or CRules.land_hops(r, x) <= hops or CData.link(r, x) >= 0:
			out.append(x)
	_near_memo[key] = out
	return out


static func _str(cx: Dictionary, a: Dictionary) -> int:
	var sm: Dictionary = cx["str"]
	var id := int(a["id"])
	if not sm.has(id):
		sm[id] = CState.strength(a)
	return int(sm[id])


static func _hold(cx: Dictionary, st: Dictionary, f: int, a: Dictionary) -> bool:
	var h: Dictionary = cx["hold"]
	var id := int(a["id"])
	if not h.has(id):
		if cx.has("v6"):
			# Version 6: the threat is what reaches the settlement this turn.
			var r := int(a["r"])
			var thr := int(cx["thr"][r])
			h[id] = CState.owner(st, r) == f and thr > 0 and defence(st, r) - CState.strength(a) < thr
			if bool(h[id]) and cx.has("sea") and not (cx["sea"] as Array).is_empty() and int(cx["sea"][r]) > 0 \
					and defence(st, r) - CState.strength(a) >= thr - int(cx["sea"][r]):
				CP.count(CP.C_SEA_HOLD, f)  # (held for a landing threat alone)
		else:
			h[id] = _must_hold(st, f, a)
		if bool(h[id]):
			# Mistakes: marching off from a threatened city (one taken last
			# turn: forgetting to garrison the conquest).
			var kn := CP.of(st, f)
			if _recent_capture(st, f, int(a["r"])):
				if _mistake(st, f, kn, CP.M_NO_GARRISON):
					h[id] = false
			elif _mistake(st, f, kn, CP.M_EMPTY_CITY):
				h[id] = false
	return bool(h[id])


## Region r was taken by f last turn (or this one).
static func _recent_capture(st: Dictionary, f: int, r: int) -> bool:
	var turn := int(st["turn"])
	for e in st["events"]:
		if str(e.get("k", "")) == "captured" and int(e.get("r", -1)) == r and int(e.get("f", -1)) == f \
				and int(e.get("turn", -100)) >= turn - 1:
			return true
	return false


## Deliberate mistake m (CP.M_*) of faction f: rolled with the state's RNG
## at the level's chance (MK_BASE + m, %); a level whose chance is 0 never
## draws (Average campaigns are unchanged). Counted (CP.MISTAKE_KEYS).
static func _mistake(st: Dictionary, f: int, kn: PackedInt32Array, m: int) -> bool:
	var p := kn[CP.MK_BASE + m]
	if p <= 0 or CState.rand(st, 100) >= p:
		return false
	CP.count(CP.MISTAKE_KEYS[m], f)
	return true


## One raid a turn: a free army marches into a rich enemy region it reaches
## this turn with no enemy field army there and none near that outmatches it.
static func _raid(st: Dictionary, f: int, free: Array, rcs: Dictionary, used: Dictionary, out: Array, cx: Dictionary) -> void:
	var best_a: Dictionary = {}
	var best_t := -1
	var best_v := 0
	var raid_w := CP.of(st, f)[CP.RAID_WEALTH]
	for a in free:
		var id := int(a["id"])
		if used.has(id) or CRules.siege_role(st, a) != 0 or _hold(cx, st, f, a):
			continue
		var rc: Dictionary = rcs[id]
		for t in CData.region_count():
			if int(rc["t"][t]) != 0:
				continue
			var o := CState.owner(st, t)
			if o < 0 or not CState.at_war(st, f, o) or int(CData.REGIONS[t]["wealth"]) < raid_w:
				continue
			if not CState.siege_at(st, t).is_empty() or not CState.battle_at(st, t).is_empty() or CRules.raider(st, t) >= 0 or _shield(st, f, t):
				continue
			if int(cx["foe"][t]) != 0 or int(cx["thr"][t]) > _str(cx, a):
				continue
			var v := CRules.region_income(st, t)
			if v > best_v:
				best_v = v
				best_t = t
				best_a = a
	if best_t >= 0:
		used[int(best_a["id"])] = 1
		out.append([int(best_a["id"]), best_t, f, CData.MODE_MARCH, 0])


## Screens: a threatened city of ours without a field army gets the nearest
## free army that can match the threat (it stands there in the field).
static func _screen(st: Dictionary, f: int, free: Array, rcs: Dictionary, used: Dictionary, out: Array, cx: Dictionary) -> void:
	var screen_pct := CP.of(st, f)[CP.SCREEN_PCT]
	for r in CState.regions_of(st, f):
		if not CState.siege_at(st, r).is_empty() or not CState.battle_at(st, r).is_empty():
			continue
		var thr := int(cx["thr"][r])
		if thr == 0:
			continue
		var guarded := false
		for a in CState.armies_in(st, r):
			if int(a["f"]) == f and CState.stance(a) == CData.STANCE_FIELD:
				guarded = true
		if guarded:
			continue
		var best: Dictionary = {}
		for a in free:
			var id := int(a["id"])
			if used.has(id) or CRules.siege_role(st, a) != 0 or int(a["r"]) == r or int(rcs[id]["t"][r]) != 0:
				continue
			if _str(cx, a) * 100 < thr * screen_pct or _hold(cx, st, f, a):
				continue
			if best.is_empty() or _str(cx, a) > _str(cx, best):
				best = a
		if not best.is_empty():
			used[int(best["id"])] = 1
			out.append([int(best["id"]), r, f, CData.MODE_MARCH, 0])
		elif CState.armies_in(st, r).is_empty():
			CP.count(CP.C_EMPTY_CITY, f)


## Stances of the armies that stay in our regions: inside the walls when the
## enemy within a turn's march is much stronger than our armies there, in
## the field otherwise (never riding out into a battle it would lose).
static func _stances(st: Dictionary, f: int, used: Dictionary, cx: Dictionary) -> void:
	var kn := CP.of(st, f)
	for r in CState.regions_of(st, f):
		if not CState.siege_at(st, r).is_empty() or not CState.battle_at(st, r).is_empty():
			continue
		var here: Array = []
		for a in CState.armies_in(st, r):
			if int(a["f"]) == f and int(a["busy"]) == 0 and not used.has(int(a["id"])):
				here.append(a)
		if here.is_empty():
			continue
		var thr := int(cx["thr"][r])
		var want := CData.STANCE_FIELD
		if thr > 0 and _sum(here) * 100 < thr * kn[CP.SHELTER_PCT]:
			want = CData.STANCE_GARRISON
		if want == CData.STANCE_FIELD and int(cx["here"][r]) != 0:
			var od := CBattle.odds(st, here, _foes_in(st, f, r), r, false, -1)
			if int(od["win"]) < kn[CP.RELIEF_WIN]:
				want = CData.STANCE_GARRISON
		for a in here:
			if CState.stance(a) != want:
				CRules.apply_order(st, f, {"t": "stance", "a": int(a["id"]), "s": want})


static func _foes_in(st: Dictionary, f: int, r: int) -> Array:
	var out: Array = []
	for a in CState.armies_in(st, r):
		if int(a["busy"]) == 0 and CState.at_war(st, f, int(a["f"])):
			out.append(a)
	return out

## An army stays to defend its region if the threat there exceeds the
## defence without it (and the region is ours).
static func _must_hold(st: Dictionary, f: int, a: Dictionary) -> bool:
	var r := int(a["r"])
	if CState.owner(st, r) != f:
		return false
	var thr := threat(st, f, r)
	if thr == 0:
		return false
	return defence(st, r) - CState.strength(a) < thr


# ------------------------------------------------------------ diplomacy ---

## Would AI faction `to` accept `what` from faction `from`?
static func accepts(st: Dictionary, from: int, to: int, what: String) -> bool:
	return why(st, from, to, what) == ""


## Why AI faction `to` would refuse `what` from `from`, in plain words for
## the diplomacy screen; "" when it would accept. The one place the rule is.
## State format 10 (campaign/cdip.gd): the score regard[to][from] +
## repute[from] must reach each treaty's floor (trade CDip.FLOOR_TRADE before
## its old tests, passage FLOOR_PASSAGE, alliance FLOOR_ALLIANCE with
## COMMON_ENEMY added when both are at war with one faction, and `to`
## threatened); "call" (vs: the enemy): an ally's call to arms, joined while
## `to` has fewer than MAX_WARS wars and WAR_RATIO_BUSY % of vs's strength.
static func why(st: Dictionary, from: int, to: int, what: String, vs: int = -1) -> String:
	var mine := faction_strength(st, to)
	var theirs := faction_strength(st, from)
	var kn := CP.of(st, to)
	var sc := CDip.score(st, to, from)
	# (docs/AI.md 61) The ambition's treaty: the kin's trade agreement is taken below the floor, whatever the strengths.
	var kin_t := kn[CP.AMB_TREATY] > 0 and CData.kin(from, to) and CData.ambition_treaty(to) == "kin"
	# (docs/AI.md 77) Lanes trade by agreement: a trade agreement whose lanes bring `to` LANE_TREATY_MIN a turn.
	var lane_t := what == "trade" and kn[CP.LANE_TREATY_MIN] > 0 and CLanes.by_agreement(st) \
			and int(CLanes.treaty_value(st, to, from)[0]) >= kn[CP.LANE_TREATY_MIN]
	match what:
		"peace":
			if CSea.pirate(to) and st.has("fleets") and not _losing_war(st, to):
				return "pirates give no quarter (a letter of marque buys their peace)"
			var since := CState.dip_since(st, from, to)
			if since < kn[CP.PEACE_MIN_TURNS]:
				return "at war only %d of %d turns" % [since, kn[CP.PEACE_MIN_TURNS]]
			# Accept when not clearly winning, after a long war, or when
			# down to few regions.
			var long_war := since >= kn[CP.PEACE_ACCEPT_LONG] and not (kn[CP.SIEGE_PEACE] != 0 and besieging(st, to, from))
			if mine * 100 < theirs * kn[CP.PEACE_ACCEPT_PCT] or long_war \
					or CState.regions_of(st, to).size() <= kn[CP.PEACE_ACCEPT_REGIONS]:
				return ""
			if since >= kn[CP.PEACE_ACCEPT_LONG]:
				return "they are besieging your town"
			return "they expect to win (the war is %d of %d turns old)" % [since, kn[CP.PEACE_ACCEPT_LONG]]
		"trade":
			var tsc := sc + (kn[CP.AMB_TREATY] if kin_t else 0) + (kn[CP.LANE_TREATY_TRUST] if lane_t else 0)
			if CDip.on(st) and tsc < CDip.FLOOR_TRADE:
				return "they do not trust you (%d, %d needed)" % [tsc, CDip.FLOOR_TRADE]
			var since2 := CState.dip_since(st, from, to)
			if since2 < kn[CP.TRADE_ACCEPT_TURNS]:
				return "at peace only %d of %d turns" % [since2, kn[CP.TRADE_ACCEPT_TURNS]]
			if kin_t or lane_t or mine * 100 < theirs * kn[CP.TRADE_ACCEPT_PCT]:
				return ""
			return "they see themselves as the stronger"
		"cancel_trade":
			return ""
		"team":
			return _why_team(st, from, to, kn)
		"marque":
			return CSea.why_marque(st, from, to)
		"passage":
			if sc < CDip.FLOOR_PASSAGE:
				return "they do not trust you (%d, %d needed)" % [sc, CDip.FLOOR_PASSAGE]
			return ""
		"alliance":
			if CSea.pirate(to) and st.has("fleets"):
				return "pirates sign no alliances (a letter of marque is their peace)"
			if CDip.allies(st, to).size() >= kn[CP.ALLY_MAX]:
				return "they have allies enough"
			var asc := sc + (CDip.COMMON_ENEMY if _common_enemy(st, from, to) else 0)
			if asc < CDip.FLOOR_ALLIANCE:
				return "they do not trust you enough (%d, %d needed)" % [asc, CDip.FLOOR_ALLIANCE]
			if not threatened(st, to, kn):
				return "they feel safe without allies"
			return ""
		"call":
			if wars(st, to).size() >= kn[CP.MAX_WARS]:
				return "they have wars enough"
			if vs >= 0 and mine * 100 < faction_strength(st, vs) * kn[CP.WAR_RATIO_BUSY]:
				return "they are too weak to fight %s" % CData.faction_name(vs)
			return ""
	return "unknown proposal"


## Faction f is threatened (format 10, the alliance rule): at war, or a
## neighbour that is not friendly is stronger than it by WAR_RATIO.
static func threatened(st: Dictionary, f: int, kn: PackedInt32Array) -> bool:
	if not wars(st, f).is_empty():
		return true
	var mine := faction_strength(st, f)
	for g in CState.nf():
		if g == f or not CState.alive(st, g) or CState.friendly(st, f, g) or not _neighbours(st, f, g):
			continue
		if faction_strength(st, g) * 100 >= mine * kn[CP.WAR_RATIO]:
			return true
	return false


## (Format 10, deterrence) The strength f would face in a war on g: g's own
## plus that of every ally of g not at war with f already and not allied to
## f (the bloc a defensive call to arms would bring). Older formats: g's own.
static func bloc_strength(st: Dictionary, f: int, g: int) -> int:
	var s := faction_strength(st, g)
	if not CDip.on(st):
		return s
	for h in CDip.allies(st, g):
		if h != f and not CState.at_war(st, h, f) and not CDip.allied(st, h, f):
			s += faction_strength(st, h)
	return s


## a and b are both at war with one faction.
static func _common_enemy(st: Dictionary, a: int, b: int) -> bool:
	for c in CState.nf():
		if c != a and c != b and CState.alive(st, c) and CState.at_war(st, a, c) and CState.at_war(st, b, c):
			return true
	return false


## A "team" proposal: state format 10 (campaign/cdip.gd): no war between
## the two teams, already allied, regard[to][from] at least CDip.FLOOR_TEAM
## and a battle fought side by side. Formats 7-9: accepted after
## TEAM_ACCEPT_TURNS turns at peace with every member of the proposer's
## team, with no war between either team, when the proposer's team is at
## most TEAM_ACCEPT_PCT % of our strength or we are losing a war (a region
## lost in the last 5 turns).
static func _why_team(st: Dictionary, from: int, to: int, kn: PackedInt32Array) -> String:
	var tf := CState.team(st, from)
	if tf == CState.team(st, to):
		return "already on one team"
	if CDip.on(st):
		for p in CState.team_members(st, tf):
			for q in CState.team_members(st, CState.team(st, to)):
				if CState.alive(st, p) and CState.alive(st, q) and CState.at_war(st, p, q):
					return "their teams are at war"
		if not CDip.allied(st, from, to):
			return "make an alliance first"
		if CDip.regard(st, to, from) < CDip.FLOOR_TEAM:
			return "their regard is %d of %d" % [CDip.regard(st, to, from), CDip.FLOOR_TEAM]
		if CDip.fought(st, to, from) < 1:
			return "you have never fought side by side"
		return ""
	var theirs := 0
	for p in CState.team_members(st, tf):
		if not CState.alive(st, p):
			continue
		theirs += faction_strength(st, p)
		for q in CState.team_members(st, CState.team(st, to)):
			if CState.alive(st, q) and CState.dip(st, p, q) == CState.WAR:
				return "their teams are at war"
		var since := CState.dip_since(st, p, to)
		if since < kn[CP.TEAM_ACCEPT_TURNS]:
			return "at peace with your team only %d of %d turns" % [since, kn[CP.TEAM_ACCEPT_TURNS]]
	if faction_strength(st, to) * kn[CP.TEAM_ACCEPT_PCT] >= theirs * 100 or _losing_war(st, to):
		return ""
	return "your team is too strong to join"


## At war and a region lost in the last 5 turns.
static func _losing_war(st: Dictionary, f: int) -> bool:
	if wars(st, f).is_empty():
		return false
	for e in st.get("chronicle", []):
		if str(e.get("k", "")) == "captured" and int(e.get("from", -2)) == f and int(e["turn"]) >= int(st["turn"]) - 5:
			return true
	return false


static func diplomacy(st: Dictionary, f: int) -> void:
	if not CState.alive(st, f) or CState.is_human(st, f):
		return
	if CSea.pirate(f) and st.has("fleets"):
		_pirate_diplomacy(st, f)
		return
	var turn := int(st["turn"])
	var mine := faction_strength(st, f)
	var my_wars := wars(st, f)
	var kn := CP.of(st, f)
	if my_wars.size() >= 2:
		CP.count(CP.C_TWO_FRONTS, f)
	# (Format 10, docs/AI.md 43) stretched: two wars, or a region lost in
	# the last 5 turns; the war we win least asks peace sooner.
	var stretch := CDip.on(st) and kn[CP.STRETCH_PEACE_PCT] > 0
	var least := _least_winning(st, f, my_wars) if stretch and (my_wars.size() >= 2 or _losing_war(st, f)) else -1
	# Peace when losing a long war.
	for g in my_wars:
		var theirs := faction_strength(st, g)
		if g == least and CState.dip_since(st, f, g) >= kn[CP.PEACE_MIN_TURNS] \
				and mine * 100 < theirs * kn[CP.STRETCH_PEACE_PCT]:
			_propose(st, f, g, "peace")
			continue
		if CState.dip_since(st, f, g) < kn[CP.PEACE_ASK_TURNS]:
			continue
		var long_war := CState.dip_since(st, f, g) >= kn[CP.PEACE_ASK_LONG] \
				and not (kn[CP.SIEGE_PEACE] != 0 and besieging(st, f, g))  # (docs/AI.md 89)
		if mine * 100 < theirs * kn[CP.PEACE_ASK_PCT] or long_war:
			_propose(st, f, g, "peace")
	if kn[CP.SK_ONE_FRONT] != 0 and my_wars.size() >= 2 and CState.grid_on(st):
		# Skilled (4.3): one front at a time: peace with every enemy but the
		# one we press hardest (the most of its regions our armies reach
		# next turn; ties: the weakest).
		_one_front(st, f, my_wars, kn)
		my_wars = wars(st, f)
	# A team with a player, only if we would accept the reverse (off by default).
	if kn[CP.TEAM_PROPOSE] > 0:
		for g in st["humans"]:
			if g != f and CState.alive(st, g) and not CState.friendly(st, f, g) and accepts(st, g, f, "team") \
					and CState.rand(st, 100) < kn[CP.TEAM_PROPOSE]:
				_propose(st, f, g, "team")
	_trade_asks(st, f, kn)
	if CDip.on(st) and kn[CP.ALLY_PROPOSE] > 0:
		_seek_ally(st, f, kn)
	if st.has("fleets"):
		# N2: a nation at war offers pirates a letter of marque.
		var mq := CSea.marque_offer(st, f)
		if mq >= 0:
			_propose(st, f, mq, "marque")
	# Opportunistic war.
	if turn < kn[CP.FIRST_WAR_TURN] or my_wars.size() >= kn[CP.MAX_WARS]:
		return
	if kn[CP.MK_BASE + CP.M_UNWISE_WAR] > 0 and _unwise_war(st, f, kn, mine):
		return
	var dip10 := CDip.on(st)
	if dip10 and kn[CP.WAR_ONE_AT_A_TIME] != 0:
		# (docs/AI.md 43) one war at a time unless every war is winning.
		for g in my_wars:
			if not _winning(st, f, g, kn, mine):
				return
	var aggr := _aggr(st)
	# (docs/AI.md 61) The ambition's war (the holder of the next region of the list) is tried first.
	var afoe := ambition_foe(st, f) if kn[CP.AMB_WAR_PCT] > 0 else -1
	var order: Array[int] = []
	if afoe >= 0:
		order.append(afoe)
	for g in CState.nf():
		if g != afoe:
			order.append(g)
	for g in order:
		if g == f or not CState.alive(st, g) or CState.dip(st, f, g) == CState.WAR:
			continue
		if tutorial_shield(st, g):
			continue  # (the guided first campaign: no war on the player's faction for its first turns)
		if CState.friendly(st, f, g) or not _neighbours(st, f, g) or CState.dip_since(st, f, g) < kn[CP.WAR_CALM_TURNS]:
			continue
		if CSea.has_marque(st, f, g):
			continue  # (N2) privateers and their patron keep the peace
		if CDip.regard(st, f, g) >= CDip.NO_WAR_REGARD:
			continue  # (format 10) never on a faction we regard well
		var kin := kn[CP.KIN_WAR_PCT] != 100 and CData.kin(f, g)  # (docs/AI.md 59) our kin (the West's tribes)
		if kin and kn[CP.KIN_WAR_PCT] <= 0:
			continue
		var theirs := bloc_strength(st, f, g)  # (format 10) with the allies a defensive call would bring
		# Weaker neighbours, or ones already fighting someone else.
		var busy := not wars(st, g).is_empty()
		var need := kn[CP.WAR_RATIO_BUSY] if busy else kn[CP.WAR_RATIO]
		if dip10 and CState.dip(st, f, g) == CState.TRADE:
			# (docs/AI.md 43) a treaty break costs repute: a better case.
			if kn[CP.WAR_PARTNER_SOLO] != 0 and not my_wars.is_empty():
				continue
			need = need * kn[CP.WAR_PARTNER_PCT] / 100
		if kin:
			need = need * kn[CP.KIN_WAR_PCT] / 100
		if mine * 100 < theirs * need:
			continue
		var chance := kn[CP.WAR_CHANCE] * aggr / 100
		if CState.is_human(st, g):
			var last := int(st["stats"].get("last_war_on_players", -100))
			if turn < kn[CP.FIRST_WAR_ON_PLAYERS] or turn - last < kn[CP.PLAYER_WAR_GAP]:
				continue
			chance = kn[CP.WAR_CHANCE_PLAYERS] * aggr / 100
		if CState.dip(st, f, g) == CState.TRADE:
			chance /= kn[CP.TRADE_WAR_DIV]
		if g == afoe:
			chance = chance * kn[CP.AMB_WAR_PCT] / 100  # (docs/AI.md 61) the ambition's war
		if CDip.regard(st, f, g) <= CDip.HATE_REGARD:
			chance *= 2  # (format 10) twice on a faction we regard badly
		if CSea.pirate(g) and st.has("fleets"):
			chance = chance * (100 + 2 * CSea.infamy(st, g)) / 100  # (N2) the nations hunt the infamous
		# Big realms start fewer wars.
		var owned := CState.regions_of(st, f).size()
		var big := kn[CP.BIG_REALM]
		if owned > big:
			chance = chance * big / owned
		if kn[CP.SK_WAR_BORDER_PCT] > 0 and CState.grid_on(st):
			# Skilled (4.8): war when their armies are away from our border,
			# hardly ever when they stand on it.
			chance = chance * (kn[CP.SK_WAR_WEAK_PCT] if _border_weak(st, f, g, kn) else kn[CP.SK_WAR_GUARDED_PCT]) / 100
		if CState.rand(st, 100) < chance:
			if dip10 and kn[CP.WAR_COVER_PCT] > 0 and CState.grid_on(st) and not war_covered(st, f, g, kn):
				CP.count(CP.C_WAR_UNCOVERED, f)
				continue  # (docs/AI.md 43) a region of ours open to g: no war on g this turn
			CRules.declare_war(st, f, g)
			if CState.is_human(st, g):
				st["stats"]["last_war_on_players"] = turn
			return


## (Format 10, docs/AI.md 43) Wars the AI can cover: every region of f whose
## settlement an army of g, or of a faction already at war with f, reaches
## within WAR_COVER_TURNS turns (the static fields, its default stance's
## march) holds at least WAR_COVER_PCT % of the strength reaching it: its
## garrison and the armies in it (defence()) and f's free armies that reach
## it this turn.
static func war_covered(st: Dictionary, f: int, g: int, kn: PackedInt32Array) -> bool:
	var mine_r := CState.regions_of(st, f)
	if mine_r.is_empty():
		return true
	if _sf.is_empty():
		site_dist(0, 0, false)
	var turns := maxi(kn[CP.WAR_COVER_TURNS], 1)
	var thr: Array[int] = []
	thr.resize(CData.region_count())
	thr.fill(0)
	for a in st["armies"]:
		var h := int(a["f"])
		if h == f or int(a["busy"]) != 0 or (h != g and not CState.at_war(st, f, h)):
			continue
		var s := CState.strength(a)
		var reach := CState.max_mp6(_default_of(a)) * turns
		var c := CState.cell(a)
		var sf := _sf_of(st, a)
		for r in mine_r:
			var d: int = (sf[r] as PackedInt32Array)[c]
			if d < CGrid.INF and d - int(_site_cost[r]) <= reach:
				thr[r] += s
	for r in mine_r:
		if thr[r] <= 0:
			continue
		var d := defence(st, r)
		for b in CState.armies_of(st, f):
			if int(b["r"]) != r and int(b["busy"]) == 0 and CRules.siege_role(st, b) == 0 and _reaches(b, r):
				d += CState.strength(b)
		if d * 100 < thr[r] * kn[CP.WAR_COVER_PCT]:
			return false
	return true


## (docs/AI.md 43) f's war on g is winning: g under PEACE_ACCEPT_PCT % of
## f's strength (`mine`), or a region of g taken by f and none of f's taken
## by g in the last 5 turns.
static func _winning(st: Dictionary, f: int, g: int, kn: PackedInt32Array, mine: int) -> bool:
	if faction_strength(st, g) * 100 < mine * kn[CP.PEACE_ACCEPT_PCT]:
		return true
	var gained := false
	for e in st.get("chronicle", []):
		if str(e.get("k", "")) != "captured" or int(e["turn"]) < int(st["turn"]) - 5:
			continue
		var by := int(e.get("f", -2))
		var from := int(e.get("from", -2))
		if by == g and from == f:
			return false
		if by == f and from == g:
			gained = true
	return gained


## (docs/AI.md 43) Of f's wars the one it wins least: the most regions lost
## to that enemy in the last 5 turns, then the strongest enemy (ties: the
## lowest index).
static func _least_winning(st: Dictionary, f: int, my_wars: Array[int]) -> int:
	var best := -1
	var best_lost := -1
	var best_s := -1
	for g in my_wars:
		var lost := 0
		for e in st.get("chronicle", []):
			if str(e.get("k", "")) == "captured" and int(e.get("f", -2)) == g and int(e.get("from", -2)) == f \
					and int(e["turn"]) >= int(st["turn"]) - 5:
				lost += 1
		var s := faction_strength(st, g)
		if lost > best_lost or (lost == best_lost and s > best_s):
			best = g
			best_lost = lost
			best_s = s
	return best


## Trade proposals of AI f (every AI faction, the pirates too: docs/AI.md 92): to neighbours at mere peace for
## TRADE_ASK_TURNS (TRADE_ASK_CHANCE % a turn), the ambition's kin treaty, the lanes' treaties. `skip`: a faction
## not asked this turn (the pirates' chosen prey), -1 none.
static func _trade_asks(st: Dictionary, f: int, kn: PackedInt32Array, skip: int = -1) -> void:
	for g in CState.nf():
		if g == f or g == skip or not CState.alive(st, g) or CState.dip(st, f, g) != CState.PEACE:
			continue
		if CState.dip_since(st, f, g) >= kn[CP.TRADE_ASK_TURNS] and _neighbours(st, f, g) \
				and CState.rand(st, 100) < kn[CP.TRADE_ASK_CHANCE]:
			_propose(st, f, g, "trade")
	if kn[CP.AMB_TREATY] > 0 and CData.ambition_treaty(f) == "kin":
		_kin_treaty(st, f, skip)
	if kn[CP.LANE_TREATY_MIN] > 0 and CLanes.by_agreement(st) and CState.grid_on(st) and not CData.SEA_LANES.is_empty():
		_lane_treaties(st, f, kn, skip)


## (N2) Pirates: never sue for peace (a letter of marque is their peace:
## CSea); at fewer than PIRATE_WARS wars, war (PIRATE_WAR_CHANCE % a turn)
## on the richest, weakest nation at sea they hold no letter from, at peace
## PIRATE_WAR_CALM turns or more: the most sea trade (and treasure afloat)
## per fleet power. (docs/AI.md 92, 2026-11-25) Then they propose trade by
## the rules every AI does (_trade_asks), never to a nation they are at war
## with (only mere peace is asked) nor to the prey their war rule chose this
## turn.
const PIRATE_WARS := 2
const PIRATE_WAR_CALM := 4
const PIRATE_WAR_CHANCE := 25


static func _pirate_diplomacy(st: Dictionary, f: int) -> void:
	var prey := _pirate_war(st, f)
	_trade_asks(st, f, CP.of(st, f), prey)


## (N2) The pirates' war rule: the prey (-1 none: PIRATE_WARS wars already, or no nation fits), war on it
## PIRATE_WAR_CHANCE % a turn.
static func _pirate_war(st: Dictionary, f: int) -> int:
	if wars(st, f).size() >= PIRATE_WARS:
		return -1
	var best := -1
	var bv := -1
	for g in CState.nf():
		if g == f or not CState.alive(st, g) or CSea.pirate(g) or CState.friendly(st, f, g) or tutorial_shield(st, g):
			continue
		if CState.dip(st, f, g) == CState.WAR or CSea.has_marque(st, f, g) or CState.dip_since(st, f, g) < PIRATE_WAR_CALM:
			continue
		if CDip.regard(st, f, g) >= CDip.NO_WAR_REGARD:
			continue  # (format 10)
		if CState.is_human(st, g):
			var last := int(st["stats"].get("last_war_on_players", -100))
			var kn := CP.of(st, f)
			if int(st["turn"]) < kn[CP.FIRST_WAR_ON_PLAYERS] or int(st["turn"]) - last < kn[CP.PLAYER_WAR_GAP]:
				continue
		var rich := 0
		for r in CState.regions_of(st, g):
			rich += CSea.sea_trade(st, r)
		var pw := 0
		for fl in st["fleets"]:
			if int(fl["f"]) == g:
				pw += CFleet.power(fl)
				rich += CSea.treasure(fl)
		var v := rich * 100 / (100 + pw)
		if v > bv:
			bv = v
			best = g
	if best >= 0 and CState.rand(st, 100) < PIRATE_WAR_CHANCE:
		CRules.declare_war(st, f, best)
		if CState.is_human(st, best):
			st["stats"]["last_war_on_players"] = int(st["turn"])
	return best


## Skilled (4.8): g's field armies that can reach one of our settlements
## next turn are at most SK_WAR_BORDER_PCT % of our field armies that can
## reach one of g's (its armies are away from the shared border).
static func _border_weak(st: Dictionary, f: int, g: int, kn: PackedInt32Array) -> bool:
	if _sf.is_empty():
		site_dist(0, 0, false)
	var near := [0, 0]
	var sides := [f, g]
	for a in st["armies"]:
		var k := sides.find(int(a["f"]))
		if k < 0 or int(a["busy"]) != 0 or CRules.siege_role(st, a) != 0:
			continue
		var full := CState.max_mp6(_default_of(a))
		var c := CState.cell(a)
		var sf := _sf_of(st, a)
		for r in CState.regions_of(st, sides[1 - k]):
			var d: int = (sf[r] as PackedInt32Array)[c]
			if d < CGrid.INF and d - int(_site_cost[r]) <= full:
				near[k] += CState.strength(a)
				break
	return near[1] * 100 <= near[0] * kn[CP.SK_WAR_BORDER_PCT]


## Skilled (4.3): at war on two fronts or more, propose peace to every
## enemy but the one whose regions our armies reach most (an AI accepts by
## its own rule, accepts(); a player is asked).
static func _one_front(st: Dictionary, f: int, my_wars: Array[int], kn: PackedInt32Array) -> void:
	var keep := -1
	var keep_n := -1
	var keep_s := 0
	for g in my_wars:
		var n := 0
		for r in CState.regions_of(st, g):
			for a in CState.armies_of(st, f):
				if int(a["busy"]) == 0 and eta(st, a, r) <= 1:
					n += 1
					break
		var s := faction_strength(st, g)
		if n > keep_n or (n == keep_n and s < keep_s):
			keep = g
			keep_n = n
			keep_s = s
	for g in my_wars:
		if g != keep and CState.dip_since(st, f, g) >= kn[CP.PEACE_MIN_TURNS]:
			_propose(st, f, g, "peace")


## (docs/AI.md 89, SIEGE_PEACE) Armies of f besiege a town of g's.
static func besieging(st: Dictionary, f: int, g: int) -> bool:
	for sg in st.get("sieges", []):
		if int(sg["f"]) == f and CState.owner(st, int(sg["r"])) == g:
			return true
	return false


## The guided first campaign (settings `tutorial` 1, `tutorial_turns` default 10; absent in every other
## campaign): the AI declares no war on a human faction until that many turns have passed.
static func tutorial_shield(st: Dictionary, g: int) -> bool:
	var sets: Dictionary = st["settings"]
	return int(sets.get("tutorial", 0)) != 0 and CState.is_human(st, g) and int(st["turn"]) < int(sets.get("tutorial_turns", 10))


## Mistake: war on a neighbour that is stronger than the level's war ratio
## allows (the same pacing as any war: calm turns, the players' war gap).
## The candidate is found from a random start among the factions.
static func _unwise_war(st: Dictionary, f: int, kn: PackedInt32Array, mine: int) -> bool:
	var turn := int(st["turn"])
	var nf := CState.nf()
	var cands: Array[int] = []
	for g in nf:
		if g == f or not CState.alive(st, g) or CState.dip(st, f, g) == CState.WAR or tutorial_shield(st, g):
			continue
		if CState.friendly(st, f, g) or not _neighbours(st, f, g) or CState.dip_since(st, f, g) < kn[CP.WAR_CALM_TURNS]:
			continue
		if CSea.has_marque(st, f, g) or CDip.regard(st, f, g) >= CDip.NO_WAR_REGARD:
			continue
		if kn[CP.KIN_WAR_PCT] != 100 and CData.kin(f, g):
			continue  # (docs/AI.md 59) nor by mistake on our kin
		if CState.is_human(st, g):
			var last := int(st["stats"].get("last_war_on_players", -100))
			if turn < kn[CP.FIRST_WAR_ON_PLAYERS] or turn - last < kn[CP.PLAYER_WAR_GAP]:
				continue
		if mine * 100 < bloc_strength(st, f, g) * kn[CP.WAR_RATIO]:
			cands.append(g)
	if cands.is_empty() or not _mistake(st, f, kn, CP.M_UNWISE_WAR):
		return false
	var g: int = cands[CState.rand(st, cands.size())]
	CRules.declare_war(st, f, g)
	if CState.is_human(st, g):
		st["stats"]["last_war_on_players"] = turn
	return true


## (Format 10) A threatened AI with fewer than ALLY_MAX allies, ALLY_PROPOSE
## % a turn, proposes an alliance to the live neighbour it regards best
## (ties: the lowest index) that is not friendly and not at war with it or
## any of its allies; an AI answers at once (accepts), a player gets the
## proposal. With settings ai_alliances 0 only players are asked.
static func _seek_ally(st: Dictionary, f: int, kn: PackedInt32Array) -> void:
	var mine_allies := CDip.allies(st, f)
	if mine_allies.size() >= kn[CP.ALLY_MAX] or not threatened(st, f, kn):
		return
	if CState.rand(st, 100) >= kn[CP.ALLY_PROPOSE]:
		return
	var ai_too := int(st["settings"].get("ai_alliances", 1)) != 0
	var side: Array = [f] + mine_allies
	var best := -1
	var bv := -1000000
	for g in CState.nf():
		if g == f or not CState.alive(st, g) or CState.friendly(st, f, g) or not _neighbours(st, f, g):
			continue
		if not ai_too and not CState.is_human(st, g):
			continue
		var bad := false
		for x in side:
			if CState.at_war(st, int(x), g):
				bad = true
		if bad or CRules.check_proposal(st, f, g, "alliance") != "":
			continue
		var v := CDip.regard(st, f, g)
		if v > bv:
			bv = v
			best = g
	if best >= 0:
		_propose(st, f, best, "alliance")


## (docs/AI.md 61) The ambition's treaty: AI f proposes a trade agreement to each live faction of its kin
## (CData.kin) at peace with it, never an alliance (an alliance takes the kin out of its other allies' side:
## measured, it opened England's Belize to the Itza); to another AI every turn (it answers by why(), the
## strength test waived and the trust floor lowered by its own AMB_TREATY), to a player on turns 1, 11, 21, ...
static func _kin_treaty(st: Dictionary, f: int, skip: int = -1) -> void:
	for g in CState.nf():
		if g == skip or not CData.kin(f, g) or not CState.alive(st, g) or CState.friendly(st, f, g) or CState.at_war(st, f, g):
			continue
		if CState.is_human(st, g) and int(st["turn"]) % 10 != 1:
			continue
		if CState.dip(st, f, g) == CState.PEACE:
			_propose(st, f, g, "trade")


## (docs/AI.md 77, 2026-11-09) Lanes trade by agreement: AI f proposes a trade agreement to each live faction at
## mere peace with it for TRADE_ASK_TURNS whose lanes with f's ports would bring f LANE_TREATY_MIN gold a turn or
## more (CLanes.treaty_value), neighbours or not: to another AI LANE_TREATY_ASK % a turn (it answers by why(), which
## takes a treaty its own lanes pay for below the trust floor and without the strength test), to a player
## TRADE_ASK_CHANCE % (the proposal waits for the answer: _propose never asks twice).
static func _lane_treaties(st: Dictionary, f: int, kn: PackedInt32Array, skip: int = -1) -> void:
	for g in CState.nf():
		if g == f or g == skip or not CState.alive(st, g) or CState.dip(st, f, g) != CState.PEACE or CState.friendly(st, f, g):
			continue
		if CState.dip_since(st, f, g) < kn[CP.TRADE_ASK_TURNS]:
			continue
		if int(CLanes.treaty_value(st, f, g)[0]) < kn[CP.LANE_TREATY_MIN]:
			continue
		var human := CState.is_human(st, g)
		if CState.rand(st, 100) >= (kn[CP.TRADE_ASK_CHANCE] if human else kn[CP.LANE_TREATY_ASK]):
			continue
		if not human:
			CP.count(CP.C_LANE_ASKS, f)
		_propose(st, f, g, "trade")
		if not human and CState.dip(st, f, g) == CState.TRADE:
			CP.count(CP.C_LANE_DEALS, f)


static func _neighbours(st: Dictionary, f: int, g: int) -> bool:
	for r in CState.regions_of(st, f):
		for e in CData.adjacent(r):
			if CState.owner(st, int(e[0])) == g:
				return true
	return false


## Proposal from AI f to g: another AI answers at once; a player gets it in
## the state's proposals to answer next turn.
static func _propose(st: Dictionary, f: int, g: int, what: String) -> void:
	if CRules.check_proposal(st, f, g, what) != "":
		return
	if CState.is_human(st, g):
		for p in st["proposals"]:
			if int(p["from"]) == f and int(p["to"]) == g:
				return
		var id := int(st["next_proposal"])
		st["next_proposal"] = id + 1
		(st["proposals"] as Array).append({"id": id, "from": f, "to": g, "what": what, "turn": int(st["turn"])})
		CRules.event(st, {"k": "proposal", "from": f, "to": g, "what": what, "id": id})
		return
	if what == "trade":
		CP.count(CP.C_TRADE_ASKS, f)
	if accepts(st, f, g, what):
		if what == "trade":
			CP.count(CP.C_TRADE_DEALS, f)
		CRules.apply_agreement(st, f, g, what)


# ------------------------------------------ the continuous overworld (v6) ---

## Sea lanes in the AI's static distance fields cost this many points (a
## property of the memoised distance fields, shared by every profile).
const FIELD_SEA := 200


## Turns army a needs to reach region r's settlement (a hostile one: its
## ring) by the static distance field of that settlement (CGrid.field: no
## zones, no borders; the rules find the real path): 0 this turn, INF never.
static func eta(st: Dictionary, a: Dictionary, r: int, full: int = -1) -> int:
	if full < 0:
		full = CState.full_mp(st, a)
	var left := mini(CState.mp(a), full) if full == CState.full_mp(st, a) and int(a["moved"]) != 0 else full
	return _eta_d(site_dist(CState.cell(a), r, not CState.friendly(st, int(a["f"]), CState.owner(st, r)),
		not no_water and CRules.amphibious(st, a)), full, left)


## Turns for distance d with `full` points a turn and `left` now.
static func _eta_d(d: int, full: int, left: int) -> int:
	if full <= 0 or d >= CGrid.INF:
		return CRules.INF
	if d <= left:
		return 0
	return 1 + (d - left - 1) / full


static var _sf: Array = []
static var _site_cost: Array[int] = []
static var _sfw: Array = []  # the same over the coastal water (amphibious armies), built on first use


## The settlements' distance fields army a plans with: over the coastal sea
## too when it is amphibious (CRules.amphibious; docs/AI.md 34), else the
## land ones. Static memos like _sf (no state: the same on every client).
static func _sf_of(st: Dictionary, a: Dictionary) -> Array:
	if _sf.is_empty():
		site_dist(0, 0, false)
	if no_water or not CRules.amphibious(st, a):
		return _sf
	return _water_fields()


static func _water_fields() -> Array:
	if _sfw.is_empty():
		CFleet.ensure()
		for k in CData.region_count():
			_sfw.append(CGrid.field(CGrid.site(k), FIELD_SEA, true))
	return _sfw


## The pack changed (CData.use_pack_script): drop the memos built from it.
static func pack_reset() -> void:
	_near_memo = {}
	_sf = []
	_site_cost = []
	_sfw = []


## Static distance from cell c to region r's settlement (ring: next to it,
## when `ring`), from the memoised fields of every settlement.
static func site_dist(c: int, r: int, ring: bool, water: bool = false) -> int:
	if _sf.is_empty():
		for k in CData.region_count():
			_sf.append(CGrid.field(CGrid.site(k), FIELD_SEA))
			_site_cost.append(CGrid.cost(CGrid.site(k)))
	var d: int = ((_water_fields() if water else _sf)[r] as PackedInt32Array)[c]
	if ring and d < CGrid.INF:
		d = maxi(d - CGrid.cost(CGrid.site(r)), 0)
	return d


## The move step with the continuous overworld (state version 6). Plans
## only, as _move_free (version 5), with turns to a region from the static
## distance fields; destinations are cells: a hostile settlement (lay siege
## or storm it), an enemy army (attack it), a region's field cell (next to
## its settlement: screens, gathering, the frontier) or camp (raids, with
## the raiding stance). Then: attack enemy armies standing in our lands when
## the odds favour it; forced march to a screen or a gathering point a turn
## sooner; armies staying in a threatened region fortify, or go inside the
## walls when far outmatched; the rest default.
## (A story campaign, campaign/cstory.gd) region r is a captain's haven and f
## has no quarrel with the captains yet: the AI leaves it alone.
## Region r is off limits to faction f's attack plans: a story haven (campaign/cstory.gd shielded), or a region of a
## human the guided first campaign shields (tutorial_shield: no siege, assault, raid, landing or blockade of it).
static func _shield(st: Dictionary, f: int, r: int) -> bool:
	if tutorial_shield(st, CState.owner(st, r)):
		return true
	return st.has("story") and (load("res://campaign/cstory.gd") as GDScript).call("shielded", st, f, r)


static func _move_grid(st: Dictionary, f: int, out: Array, cx_in: Dictionary = {}) -> void:
	var kn := CP.of(st, f)
	var nreg := CData.region_count()
	var etas := {}
	var free: Array = []
	var want := {}  # army id -> stance
	var hostile: Array[bool] = []
	for r in nreg:
		hostile.append(not CState.friendly(st, f, CState.owner(st, r)))
	for a in CState.armies_of(st, f):
		if int(a["busy"]) != 0 or fleet_reserved.has(int(a["id"])):
			continue
		CRules._drop_march(a)
		if int(a["moved"]) != 0 or CRules.siege_role(st, a) == 2:
			continue
		var full := CState.max_mp6(_default_of(a))
		var t: Array[int] = []
		var c := CState.cell(a)
		var sf := _sf_of(st, a)
		for r in nreg:
			var d: int = (sf[r] as PackedInt32Array)[c]
			if d >= CGrid.INF:
				t.append(CRules.INF)
				continue
			if hostile[r]:
				d = maxi(d - _site_cost[r], 0)
			t.append(0 if d <= full else 1 + (d - full - 1) / full)
		etas[int(a["id"])] = {"t": t}
		free.append(a)
		want[int(a["id"])] = CData.ST_DEFAULT
	var cx := cx_in if not cx_in.is_empty() else _context6(st, f)
	cx.erase("cover")  # (the fleet AI may have embarked armies since it was filled)
	if kn[CP.SEA_AWAY_PCT] > 0 and cx.has("sea") and not (cx["sea"] as Array).is_empty():
		# (Garrisons against landings, docs/AI.md 12.2) An army needed at home
		# plans nothing on another landmass (no expedition across a sea lane).
		for a in free:
			if not needed_home(st, f, a, cx):
				continue
			var land := int(CData.REGIONS[int(a["r"])]["land"])
			var t: Array = etas[int(a["id"])]["t"]
			for r in nreg:
				if int(CData.REGIONS[r]["land"]) != land:
					t[r] = CRules.INF
	var used := {}
	if kn[CP.LANDLESS_MARCH] != 0 and CRules.landless(st, f):
		_landless6(st, f, free, etas, used, out)
	_sieges_grid(st, f, free, etas, used, out, cx)
	_hunt(st, f, free, used, out, cx)
	# Attack plans.
	var targets: Array = []
	for t in nreg:
		var o := CState.owner(st, t)
		if not CState.at_war(st, f, o) or not CState.battle_at(st, t).is_empty() or not CState.siege_at(st, t).is_empty():
			continue
		if _shield(st, f, t):
			continue
		var now: Array = []
		var soon: Array = []
		for a in free:
			var id := int(a["id"])
			if used.has(id) or CRules.siege_role(st, a) != 0:
				continue
			var tt := int(etas[id]["t"][t])
			if tt == 0:
				now.append(a)
			elif tt == 1:
				soon.append(a)
		if now.is_empty() and soon.is_empty():
			continue
		var d := maxi(target_defence(st, f, t), 1)
		if kn[CP.SK_REACH_DEF_PCT] > 0:
			# Skilled (4.10): the owner's field armies that can be at the
			# settlement next turn count too (strike where they are not).
			d += _reach_def(st, f, cx, t) * kn[CP.SK_REACH_DEF_PCT] / 100
		var val := _amb_value(st, f, t, kn)  # (docs/AI.md 61: + the ambition's share; region_value off the list)
		if o >= 0 and CState.is_human(st, o):
			val = val * kn[CP.HUMAN_VALUE_PCT] / 100
		var score := val * 1000 / d
		if kn[CP.TARGET_NEAREST] != 0:
			score = (1 << 20 if not now.is_empty() else 0) + val  # the nearest, defence not weighed
		# extra: what the AI's defence estimate adds to the formula's
		# defenders (half the hostile armies next to it, the reach).
		targets.append({"t": t, "def": d, "now": now, "soon": soon, "score": score, "extra": maxi(d - defence(st, t), 0)})
	targets.sort_custom(func(x, y): return x["score"] > y["score"] or (x["score"] == y["score"] and x["t"] < y["t"]))
	for tg in targets:
		_attack6(st, f, tg, etas, used, out, cx, want)
	# Idle armies take a fair chance.
	for a in free:
		var id := int(a["id"])
		if used.has(id) or int(a.get("idle", 0)) < kn[CP.IDLE_TURNS] or CRules.siege_role(st, a) != 0 or _hold(cx, st, f, a):
			continue
		var best := -1
		var best_v := 0
		var best_win := 0
		for tg in targets:
			var t := int(tg["t"])
			if int(etas[id]["t"][t]) != 0 or not CState.siege_at(st, t).is_empty() or not CState.battle_at(st, t).is_empty():
				continue
			var od := CBattle.odds(st, [a], _defenders6(st, t), t, true)
			if int(od["win"]) >= _thr(st, kn, CP.IDLE_WIN) and _amb_value(st, f, t, kn) > best_v:
				best_v = _amb_value(st, f, t, kn)
				best = t
				best_win = int(od["win"])
		if best >= 0:
			used[id] = 1
			if best_win < 50:
				CP.count(CP.C_BAD_ODDS, f)
			if CP.log_on:
				CP.note(st, {"k": "idle", "f": f, "t": best, "win": best_win, "go": 1})
			_go(out, a, CGrid.site(best), f, CData.MODE_ASSAULT if kn[CP.ASSAULT_ALWAYS] != 0 else CData.MODE_SIEGE)
	if kn[CP.SK_SAFE_WIN] > 0:
		_fall_back(st, f, free, etas, used, out, cx)
	if kn[CP.STANCES] != 0:
		_raid6(st, f, free, etas, used, out, cx, want)
	_screen6(st, f, free, etas, used, out, cx, want)
	if kn[CP.SK_RALLY] > 0:
		_rally(st, f, free, used, out, cx)
	# The rest march towards the frontier (docs/AI.md 61: with an ambition, to the frontier facing its next
	# region when one such is in reach).
	var dist := _frontier_dist(st, f)
	var facing: Array[int] = []
	var atg := _amb_target(st, f) if kn[CP.AMB_TARGET_PCT] > 0 and not no_amb_march else -1
	if atg >= 0:
		for e in CData.adjacent(atg):
			var n := int(e[0])
			if dist[n] == 0 and CState.friendly(st, f, CState.owner(st, n)) and not facing.has(n):
				facing.append(n)
	for a in free:
		var id := int(a["id"])
		if used.has(id) or CRules.siege_role(st, a) != 0:
			continue
		var r := int(a["r"])
		if (dist[r] == 0 and CState.owner(st, r) == f) or _hold(cx, st, f, a):
			continue
		var et: Array = etas[id]["t"]
		var best := -1
		for n in facing:
			if int(et[n]) >= CRules.INF or not CState.siege_at(st, n).is_empty() or n == r:
				continue
			if best < 0 or int(et[n]) < int(et[best]) or (int(et[n]) == int(et[best]) and n < best):
				best = n
		var faced := best >= 0
		for n in nreg:
			if faced:
				break
			if dist[n] != 0 or int(et[n]) >= CRules.INF or not CState.siege_at(st, n).is_empty() \
					or not CState.friendly(st, f, CState.owner(st, n)) or n == r:
				continue
			if best < 0 or int(et[n]) < int(et[best]) or (int(et[n]) == int(et[best]) and n < best):
				best = n
		if best >= 0:
			used[id] = 1
			_go(out, a, _toward(st, f, a, CState.field_cell(best), cx), f, CData.MODE_SIEGE)
	if kn[CP.STANCES] != 0:
		_stances6(st, f, free, used, cx, want, out)
	for a in free:
		var id := int(a["id"])
		if CState.army_index(st, id) >= 0 and int(a["busy"]) == 0 and CState.stance(a) != int(want[id]):
			CRules.apply_order(st, f, {"t": "stance", "a": id, "s": int(want[id])})


## (2026-11-12, docs/AI.md 80; rule e) A faction with no region: every free army not in a siege storms the nearest
## town of a faction it is at war with (or an independent's) it can reach (turns by etas, then the lower defence, then
## the lower index), no odds weighed: its men melt away every turn it holds nothing. A town besieged by a third party
## or in a battle is skipped; one besieged by our side is joined.
static func _landless6(st: Dictionary, f: int, free: Array, etas: Dictionary, used: Dictionary, out: Array) -> void:
	for a in free:
		var id := int(a["id"])
		if used.has(id) or CRules.siege_role(st, a) != 0 or CRules.afloat(a):
			continue
		var et: Array = etas[id]["t"]
		var best := -1
		var best_k := 0
		for t in CData.region_count():
			var o := CState.owner(st, t)
			if o == f or not CState.at_war(st, f, o) or int(et[t]) >= CRules.INF or not CState.battle_at(st, t).is_empty():
				continue
			var sg := CState.siege_at(st, t)
			if not sg.is_empty() and not CState.friendly(st, f, int(sg["f"])):
				continue
			var k := int(et[t]) * 1000000 + mini(target_defence(st, f, t), 999999)
			if best < 0 or k < best_k:
				best = t
				best_k = k
		if best >= 0:
			used[id] = 1
			if CP.log_on:
				CP.note(st, {"k": "landless", "f": f, "t": best, "go": 1})
			_go(out, a, CGrid.site(best), f, CData.MODE_ASSAULT)


## A copy-free view of army a at the default stance (for its full points).
static func _default_of(a: Dictionary) -> Dictionary:
	return {"units": a["units"], "stance": CData.ST_DEFAULT}


## A march toward cell dest more than a turn and a half away goes to a
## waypoint instead: about a turn down the static distance field of dest's
## region's settlement, backed off out of enemy zones and lands it may not
## enter (the AI re-plans every turn; short searches stay cheap).
static func _toward(st: Dictionary, f: int, a: Dictionary, dest: int, cx: Dictionary) -> int:
	var r := CGrid.region(dest)
	if r < 0:
		return dest
	var full := CState.max_mp6(_default_of(a))
	var wet := not no_water and CRules.amphibious(st, a)  # (docs/AI.md 34: by the coastal water too)
	if wet:
		CFleet.ensure()
	var fld := CGrid.field(CGrid.site(r), FIELD_SEA, wet)
	var c := CState.cell(a)
	if fld[c] >= CGrid.INF or fld[c] - fld[dest] <= full * CP.of(st, f)[CP.TOWARD_PCT] / 100:
		return dest
	var zm := _zm_of(st, f, a, cx)
	var trail: Array[int] = []
	var start_d := fld[c]
	for guard in 60:
		var nx := CGrid.downhill(fld, c, FIELD_SEA, wet)
		if nx < 0 or start_d - fld[nx] > full:
			break
		c = nx
		trail.append(c)
	for k in range(trail.size() - 1, -1, -1):
		var tc: int = trail[k]
		if zm[tc] == 0 and CGrid.site_region(tc) < 0 and CRules.can_enter(st, f, CGrid.region(tc)) == "":
			return tc
	return dest


## The enemy zones army a of faction f marches by (docs/AI.md 54): the
## side's mask (cached in cx "zone"); when a stands inside an enemy zone, a
## copy with the zones it stands in opened as CRules.plan_path opens them
## (CRules.held_zones: the cells next to that enemy and every other army's
## zone stay closed), so a waypoint or a refuge the march can reach is not
## refused and none it cannot is picked (2026-11-02).
static func _zm_of(st: Dictionary, f: int, a: Dictionary, cx: Dictionary) -> PackedInt32Array:
	var zm: PackedInt32Array = cx["zone"] if cx.has("zone") else PackedInt32Array()
	if zm.is_empty():
		zm = CRules.zone_mask(st, f)
		cx["zone"] = zm
	if zm[CState.cell(a)] > 0:
		zm = zm.duplicate()
		CRules.held_zones(st, a, zm)
	return zm


static func _go(out: Array, a: Dictionary, c: int, f: int, mode: int, tgt: int = -1) -> void:
	out.append([int(a["id"]), c, f, mode, 0, tgt])


## Odds as win chances (docs/AI.md 12.1): the aggression setting (Calm 70,
## Normal 100, Aggressive 130) shifts every threshold 10 points: _thr for a
## chance of ours needed to act (attack, stand: lower when aggressive),
## _thr_foe for the enemy's chance that makes us retreat (higher). A knob
## of 0 (off) or above 100 (never) is not shifted.
static func _shift(st: Dictionary) -> int:
	return clampi((_aggr(st) - 100) / 3, -10, 10)


static func _thr(st: Dictionary, kn: PackedInt32Array, k: int) -> int:
	var v := kn[k]
	return v if v <= 0 or v > 100 else clampi(v - _shift(st), 1, 99)


static func _thr_foe(st: Dictionary, kn: PackedInt32Array, k: int) -> int:
	var v := kn[k]
	return v if v <= 0 or v > 100 else clampi(v + _shift(st), 1, 100)


## The formula's chance (%) of armies `att` storming region t's settlement
## (defenders `defs`, _defenders6) with siege kit `kit` (0 on arrival, 2
## after a full siege), the defence raised by `extra` (the estimate's
## armies next to it). On arrival, 0 when the storm could not take the town
## whatever the strengths (_arrival_block: docs/AI.md 60, 87).
static func _odds_on(st: Dictionary, t: int, att: Array, defs: Array, kit: int, extra: int) -> int:
	if kit == 0 and _arrival_block(st, t, att, defs) != "":
		return 0
	var s := CBattle.strengths(st, att, defs, t, true, -2, kit)
	return int(CBattle.odds_of(int(s[0]), int(s[1]) + extra)["win"])


## (Veterancy, docs/AI.md 74; CP.VET_CARE) Army a's levelled share: % of its strength (men x price per man) in
## units with a level, each weighted by its level / 3 (0-100).
static func _vet_share(a: Dictionary) -> int:
	var s := 0
	var v := 0
	for u in a["units"]:
		var ty := CState.unit_type(u)
		var w := int(u["n"]) * UT.price_of(ty) / maxi(UT.size_of(ty), 1)
		s += w
		if u.has("xp"):
			v += w * CState.vet_level(u) / 3
	return v * 100 / maxi(s, 1)


## Our chance `win` (%) of a battle army a would fight, as the AI weighs it: the chance of losing counted
## VET_CARE % more for a fully levelled army (its share, _vet_share); `win` itself without veterans or at Easy.
static func _care_win(kn: PackedInt32Array, a: Dictionary, win: int) -> int:
	if kn[CP.VET_CARE] <= 0 or a.is_empty():
		return win
	var sh := _vet_share(a)
	if sh <= 0:
		return win
	return maxi(100 - (100 - win) * (100 + kn[CP.VET_CARE] * sh / 100) / 100, 0)


## Our chance (%) standing fortified in the field with strength `mine`
## against `att` (the field defender's edge counted).
static func _stand_win(att: int, mine: int) -> int:
	var d := mine * CData.FORTIFY_DEF_PCT / 100 * int(CBattle.FIELD_DEF_PCT[CBattle._pack_ix()]) / 100
	return 100 - int(CBattle.odds_of(att, d)["win"])


## Decision log (CP.log_on, tests/ai_odds_probe.gd only): the formula's chance
## of armies `go` storming region t on arrival ("win"), the chance of the AI's
## own estimate p against d ("est") and the strength ratio (%).
static func _log_attack(st: Dictionary, f: int, kind: String, t: int, go: Array, p: int, d: int, launched: int) -> void:
	var od := CBattle.odds(st, go, _defenders6(st, t), t, true)
	CP.note(st, {"k": kind, "f": f, "t": t, "win": int(od["win"]), "est": int(CBattle.odds_of(p, d)["win"]),
		"ratio": p * 100 / maxi(d, 1), "go": launched})


## (docs/AI.md 87) What would keep armies `att` storming region t's settlement on arrival from taking it whatever the
## strengths (CBattle.capture_block of the battle CRules._assault6 would start: "walls", no way through stone walls;
## "fort", a West fort the battle AI would not storm, so the fort holds): its kind, "" when nothing does.
static func _arrival_block(st: Dictionary, t: int, att: Array, defs: Array) -> String:
	if att.is_empty() or CState.walls(st, t) <= 0:
		return ""
	var ids: Array = []
	for a in att:
		ids.append(int(a["id"]))
	var dids: Array = []
	for a in defs:
		dids.append(int(a["id"]))
	var b := {"id": -1, "r": t, "turn": int(st["turn"]), "att": ids, "def": dids, "att_f": int(att[0]["f"]),
		"def_f": CState.owner(st, t), "reinf": [], "settlement": 1}
	return str(CBattle.capture_block(st, b).get("k", ""))


## The formula's chance (%) of armies `att` storming besieged region r now,
## with the equipment the siege has built (CBattle.kit_of); 0 when the
## assault could not take the town (no way through the walls yet, or the fort
## would hold: CBattle.capture_block; docs/AI.md 60, 87).
static func _storm_win(st: Dictionary, att: Array, r: int) -> int:
	var kit := CBattle.kit_of(st, {"kind": "assault", "r": r})
	if not att.is_empty() and not CBattle.capture_block(st, CBattle.preview_battle(st, att, CRules.besieged_armies(st, r),
			r)).is_empty():
		return 0  # (the siege's ladders come after a turn, a ram after two; a fort wants its edge or guns)
	var s := CBattle.strengths(st, att, CRules.besieged_armies(st, r), r, true, -2, kit)
	return int(CBattle.odds_of(int(s[0]), int(s[1]))["win"])


## Armies of region r's owner's side inside or next to its settlement.
static func _defenders6(st: Dictionary, r: int) -> Array:
	var o := CState.owner(st, r)
	var out: Array = []
	if o < 0:
		return out
	var s := CGrid.site(r)
	for a in st["armies"]:
		if CState.friendly(st, int(a["f"]), o) and CGrid.cheb(CState.cell(a), s) <= 1:
			out.append(a)
	return out


## _context for version 6: "thr" per region the strength of the enemy
## armies that reach its settlement this turn (by eta), "foe" 1 if an enemy
## army stands in the field in the region, "here" 1 if any enemy army
## stands there; "str", "hold" as in _context.
static func _context6(st: Dictionary, f: int) -> Dictionary:
	var n := CData.region_count()
	var thr: Array[int] = []
	var foe: Array[int] = []
	var here: Array[int] = []
	thr.resize(n)
	foe.resize(n)
	here.resize(n)
	thr.fill(0)
	foe.fill(0)
	here.fill(0)
	var sm := {}
	if _sf.is_empty():
		site_dist(0, 0, false)
	for a in st["armies"]:
		if int(a["busy"]) != 0 or not CState.at_war(st, f, int(a["f"])):
			continue
		var s := CState.strength(a)
		sm[int(a["id"])] = s
		var ar := int(a["r"])
		here[ar] = 1
		if not CRules.inside(st, a):
			foe[ar] = 1
		var full := CState.max_mp6(_default_of(a))
		var c := CState.cell(a)
		var sf := _sf_of(st, a)
		for r in n:
			# Within its march of the settlement (of the ring for a city of
			# ours, hostile to it): "thr" for our regions, "near" for all.
			var d: int = (sf[r] as PackedInt32Array)[c]
			if d < CGrid.INF and d - int(_site_cost[r]) <= full:
				thr[r] += s
	var sea: Array[int] = []
	var far: Array[int] = []
	if CFleet.on(st):
		# (docs/AI.md 12.2) "sea": the landings that can come within
		# SEA_GUARD_TURNS (held against, as "thr"); "far": a turn later too
		# (what an army leaving the landmass must leave covered: it cannot be
		# back sooner).
		var both := _sea_threat(st, f, CP.of(st, f)[CP.SEA_GUARD_TURNS])
		sea = both[0]
		var far_sea: Array[int] = both[1]
		far.resize(n)
		for r in n:
			far[r] = thr[r] + far_sea[r]
			thr[r] += sea[r]
	var out := {"thr": thr, "foe": foe, "here": here, "str": sm, "hold": {}, "v6": 1, "sea": sea, "far": far}
	if CP.of(st, f)[CP.SEA_SCREEN] != 0:
		out["sea_screen"] = 1
	return out


## Garrisons against landings (docs/AI.md 12.2; a pack with ships): per
## region, the troops hostile fleets can land at the beach of each coastal
## region of ours within `turns` turns after this one (a straight-line
## voyage at the fleet's pace, as the fleet AI estimates it: _turns), and
## within a turn more ([near, far]). A fleet
## counts what it carries, and SEA_LIFT_PCT of the strongest army of its side
## that fits its free room and can board it: one beside it (CFleet.near_fleet)
## boards and sails this turn, one within a turn's sail of it is fetched and
## lands a turn later (the fleet AI's own transport). Fleets of the factions
## at war with f count in full, those of a faction merely at peace with f (no
## trade, no alliance) SEA_PEACE_PCT (Skilled: a likely war). The flota and
## story fleets do not count.
static func _sea_threat(st: Dictionary, f: int, turns: int) -> Array:
	var n := CData.region_count()
	var out: Array[int] = []
	out.resize(n)
	out.fill(0)
	var out2: Array[int] = out.duplicate()
	var kn := CP.of(st, f)
	if turns < 0:
		return [out, out2]
	var beaches: Array[int] = []
	for r in CState.regions_of(st, f):
		if CFleet.beach(r) >= 0:
			beaches.append(r)
	if beaches.is_empty():
		return [out, out2]
	for e in CFleet.fleets(st):
		var g := int(e["f"])
		if g == f or g < 0 or (e["ships"] as Array).is_empty() or CSea.is_flota(e) or e.has("sto"):
			continue
		var pct := 0
		if CState.at_war(st, f, g):
			pct = 100
		elif CState.dip(st, f, g) == CState.PEACE and not CState.friendly(st, f, g):
			pct = kn[CP.SEA_PEACE_PCT]
		if pct <= 0:
			continue
		var sp := maxi(CFleet.speed(e), 1)
		var here := CFleet.cell(e)
		var cargo := 0
		for a in e["carry"]:
			cargo += CState.strength(a)
		var lift_now := 0   # an army beside the fleet: aboard and away this turn
		var lift_next := 0  # one within a turn's sail: fetched, lands a turn later
		var room := CFleet.capacity(e) - CFleet.carried_units(e)
		if room > 0 and kn[CP.SEA_LIFT_PCT] > 0:
			for a in st["armies"]:
				if int(a["f"]) != g or int(a["busy"]) != 0 or CState.unit_count(a) > room:
					continue
				if CFleet.near_fleet(a, e):
					lift_now = maxi(lift_now, CState.strength(a))
				elif CGrid.octile(here, CState.cell(a)) <= sp:
					lift_next = maxi(lift_next, CState.strength(a))
			lift_now = lift_now * kn[CP.SEA_LIFT_PCT] / 100
			lift_next = lift_next * kn[CP.SEA_LIFT_PCT] / 100
		if cargo + lift_now + lift_next <= 0:
			continue
		for r in beaches:
			var tt := CGrid.octile(here, CFleet.beach(r)) / sp
			# within `turns` (held against), and a turn later ("far": what an
			# army leaving the landmass must leave covered)
			for k in 2:
				var s := 0
				if tt <= turns + k:
					s = cargo + lift_now
				if tt + 1 <= turns + k:
					s = maxi(s, cargo + lift_next)
				if k == 0:
					out[r] += s * pct / 100
				else:
					out2[r] += s * pct / 100
	return [out, out2]


## (Garrisons against landings, docs/AI.md 12.2) Army a must not leave its
## landmass (across a sea lane or aboard a fleet: it cannot come back within
## the turn): a region of ours on that landmass whose settlement a reaches
## this turn is threatened (cx "far": the enemy armies that reach it and the
## troops hostile fleets can land there a turn later than the garrisons count)
## beyond SEA_AWAY_PCT % of what would
## defend it without a (its garrison, the armies in it, our other armies that
## reach it this turn). 0: off (Easy).
static func needed_home(st: Dictionary, f: int, a: Dictionary, cx: Dictionary) -> bool:
	var pct := CP.of(st, f)[CP.SEA_AWAY_PCT]
	if pct <= 0:
		return false
	var land := int(CData.REGIONS[int(a["r"])]["land"])
	var tf: Array = cx["far"] if cx.has("far") and not (cx["far"] as Array).is_empty() else cx["thr"]
	if not cx.has("cover"):
		cx["cover"] = {}
	var cover: Dictionary = cx["cover"]
	for r in CState.regions_of(st, f):
		var thr := int(tf[r])
		if thr <= 0 or int(CData.REGIONS[r]["land"]) != land:
			continue
		var mine := 0
		if int(a["r"]) == r:
			mine = _str(cx, a)
		elif not _reaches(a, r):
			continue
		elif int(a["busy"]) == 0 and CRules.siege_role(st, a) == 0:
			mine = _str(cx, a)
		if not cover.has(r):
			# What defends r this turn: its garrison and the armies in it, and
			# our free armies elsewhere that reach its settlement.
			var d := defence(st, r)
			for b in CState.armies_of(st, f):
				if int(b["r"]) != r and int(b["busy"]) == 0 and CRules.siege_role(st, b) == 0 and _reaches(b, r):
					d += _str(cx, b)
			cover[r] = d
		if int(cover[r]) - mine < thr * pct / 100:
			return true
	return false


## Army a reaches region r's settlement this turn (the static field, its
## default stance's points).
static func _reaches(a: Dictionary, r: int) -> bool:
	if _sf.is_empty():
		site_dist(0, 0, false)
	return site_dist(CState.cell(a), r, false, not no_water and CRules.amphibious({}, a)) <= CState.max_mp6(_default_of(a))


static func _attack6(st: Dictionary, f: int, tg: Dictionary, _etas: Dictionary, used: Dictionary, out: Array,
		cx: Dictionary, want: Dictionary) -> void:
	var t := int(tg["t"])
	var d := int(tg["def"])
	var kn := CP.of(st, f)
	# Odds as win chances (docs/AI.md 12.1): the formula's chance of the armies
	# storming the settlement on arrival (its defenders, walls against no
	# kit, ground) with the estimate's extra defence; ATTACK_WIN to go,
	# armies sent until COMMIT_WIN.
	var need := _thr(st, kn, CP.ATTACK_WIN)
	var commit := maxi(_thr(st, kn, CP.COMMIT_WIN), need)
	var defs := _defenders6(st, t)
	var extra := int(tg["extra"])
	var now: Array = []
	var soon: Array = []
	for a in tg["now"]:
		if not used.has(int(a["id"])) and not _hold(cx, st, f, a):
			now.append(a)
	for a in tg["soon"]:
		if not used.has(int(a["id"])) and not _hold(cx, st, f, a):
			soon.append(a)
	for a in now + soon:
		_str(cx, a)
	var sm: Dictionary = cx["str"]
	var by_strength := func(x, y): return int(sm[int(x["id"])]) > int(sm[int(y["id"])]) \
		or (int(sm[int(x["id"])]) == int(sm[int(y["id"])]) and int(x["id"]) < int(y["id"]))
	now.sort_custom(by_strength)
	soon.sort_custom(by_strength)
	var p_now := 0
	var p_soon := 0
	for a in now:
		p_now += _str(cx, a)
	for a in soon:
		p_soon += _str(cx, a)
	var site := CGrid.site(t)
	var lay := CData.MODE_ASSAULT if kn[CP.ASSAULT_ALWAYS] != 0 else CData.MODE_SIEGE
	var w_now := _odds_on(st, t, now, defs, 0, extra) if not now.is_empty() else 0
	# A siege (more armies on the way, at SIEGE_WIN against the full kit) is
	# preferred to a storm on arrival short of COMMIT_WIN.
	# (docs/AI.md 60: stone walls with no way through on arrival: one army may sit down before them too, the siege
	# brings ladders next turn.)
	# (docs/AI.md 87: or a fort that would hold against a storm on arrival)
	var shut := not now.is_empty() and _arrival_block(st, t, now, defs) != ""
	var can_siege := not now.is_empty() and (not soon.is_empty() or now.size() > 1 or shut) \
			and _odds_on(st, t, now, defs, 2 if lay == CData.MODE_SIEGE else 0, extra) >= _thr(st, kn, CP.SIEGE_WIN)
	if w_now >= need and (w_now >= commit or not can_siege or lay == CData.MODE_ASSAULT):
		var sent := 0
		var n_sent := 0
		for a in now:
			used[int(a["id"])] = 1
			_go(out, a, site, f, CData.MODE_ASSAULT)
			sent += _str(cx, a)
			n_sent += 1
			if n_sent < now.size() and _odds_on(st, t, now.slice(0, n_sent), defs, 0, extra) >= commit:
				break
		if n_sent == 1 and not soon.is_empty():
			CP.count(CP.C_TRICKLED, f)
		if n_sent >= 2 and kn[CP.SK_SUPPORT] != 0:
			CP.count(CP.C_SK_TIMED, f)  # Skilled: two armies or more strike together
		if CP.log_on:
			_log_attack(st, f, "assault", t, now.slice(0, n_sent), sent, d, 1)
		return
	if can_siege:
		for a in now:
			used[int(a["id"])] = 1
			_go(out, a, site, f, lay)
		if CP.log_on:
			_log_attack(st, f, "siege" if lay == CData.MODE_SIEGE else "assault", t, now, p_now, d, 1)
		return
	# Mistake: attacking at poor odds with what is there (one roll a turn).
	if not now.is_empty() and not cx.has("mk_odds") and kn[CP.MK_BASE + CP.M_BAD_ODDS] > 0:
		cx["mk_odds"] = 1
		if _mistake(st, f, kn, CP.M_BAD_ODDS):
			CP.count(CP.C_BAD_ODDS, f)
			for a in now:
				used[int(a["id"])] = 1
				_go(out, a, site, f, CData.MODE_ASSAULT)
			if CP.log_on:
				_log_attack(st, f, "mistake", t, now, p_now, d, 1)
			return
	# (docs/AI.md 89, WALL_APPROACH) Walls that shut a storm on arrival: the armies a march away are weighed for the
	# siege they would lay (the full kit, SIEGE_WIN), not for the storm on arrival (0 there), so they come and sit down.
	var gkit := 0
	if kn[CP.WALL_APPROACH] != 0 and not soon.is_empty() and _arrival_block(st, t, now + soon, defs) != "":
		gkit = 2
		need = _thr(st, kn, CP.SIEGE_WIN)
	if soon.is_empty() or _odds_on(st, t, now + soon, defs, gkit, extra) < need:
		if CP.log_on and not now.is_empty():
			_log_attack(st, f, "refused", t, now, p_now, d, 0)
		return
	if kn[CP.GATHER] == 0:
		# No gathering: the armies go as they are, arriving a turn apart.
		if not now.is_empty():
			CP.count(CP.C_TRICKLED, f)
		for a in now + soon:
			used[int(a["id"])] = 1
			_go(out, a, site, f, CData.MODE_ASSAULT)
		if CP.log_on and not now.is_empty():
			_log_attack(st, f, "rush", t, now, p_now, d, 1)
		return
	# Concentrate: gather within support range of each other a march short
	# of the target, on the way the strongest of them would come (down the
	# target's distance field, backed off out of enemy zones); attack next
	# turn.
	var all: Array = now + soon
	var lead: Dictionary = all[0]
	var wet := not no_water and CRules.amphibious(st, lead)  # (docs/AI.md 34)
	if wet:
		CFleet.ensure()
	var fld := CGrid.field(site, FIELD_SEA, wet)
	var full := CState.max_mp6(_default_of(lead))
	# (The side's mask, no zone opened: every gathering army must be able to
	# end its march there, not only the lead; 2026-11-02.)
	var zm: PackedInt32Array = cx["zone"] if cx.has("zone") else PackedInt32Array()
	if zm.is_empty():
		zm = CRules.zone_mask(st, f)
		cx["zone"] = zm
	var trail: Array[int] = [CState.cell(lead)]
	var c := CState.cell(lead)
	for guard in 200:
		if fld[c] <= full * kn[CP.GATHER_PCT] / 100:
			break
		var nx := CGrid.downhill(fld, c, FIELD_SEA, wet)
		if nx < 0:
			break
		c = nx
		trail.append(c)
	var sc := -1
	var foes: Array = []
	var gskip := {}
	if kn[CP.SK_STAGE_SAFE] > 0:
		foes = _foes6(st, f)
		for a in all:
			gskip[int(a["id"])] = 1
	for k in range(trail.size() - 1, -1, -1):
		var tc: int = trail[k]
		if zm[tc] == 0 and CGrid.site_region(tc) < 0 and CRules.can_enter(st, f, CGrid.region(tc)) == "":
			# Skilled (4.4): not where the enemy can fall on the gathering
			# armies next turn at SK_STAGE_SAFE % (further back instead).
			if kn[CP.SK_STAGE_SAFE] > 0 and k > 0 and _danger(st, f, tc, p_now + p_soon, foes, gskip, kn) >= _thr_foe(st, kn, CP.SK_STAGE_SAFE):
				continue
			sc = tc
			break
	if sc < 0:
		return
	var n2 := 0
	for a in all:
		var id := int(a["id"])
		used[id] = 1
		if CGrid.cheb(CState.cell(a), sc) > 1:
			var dist := maxi(fld[CState.cell(a)] - fld[sc], 0)
			if dist > CState.max_mp6(_default_of(a)) and dist <= CState.max_mp6({"units": a["units"], "stance": CData.ST_FORCED}) \
					and CState.friendly(st, f, CState.owner(st, int(a["r"]))):
				want[id] = CData.ST_FORCED  # a turn sooner on a forced march
			_go(out, a, sc, f, CData.MODE_SIEGE)
		n2 += 1
		if n2 < all.size() and _odds_on(st, t, all.slice(0, n2), defs, gkit, extra) >= commit:
			break


## Version 6 sieges (as _sieges_free; armies that reach the ring this turn).
static func _sieges_grid(st: Dictionary, f: int, free: Array, etas: Dictionary, used: Dictionary, out: Array,
		cx: Dictionary) -> void:
	for sg in (st["sieges"] as Array).duplicate():
		var r := int(sg["r"])
		if CState.siege_at(st, r).is_empty() or not CState.battle_at(st, r).is_empty():
			continue
		var o := CState.owner(st, r)
		var site := CGrid.site(r)
		if int(sg["f"]) == f and tutorial_shield(st, o):
			for a in CRules.besiegers(st, r):
				used[int(a["id"])] = 1  # (the tutorial's shield: no storm, no one joins)
			continue
		if int(sg["f"]) == f:
			var bs := CRules.besiegers(st, r)
			var join: Array = []
			for a in free:
				var id := int(a["id"])
				if not used.has(id) and CRules.siege_role(st, a) == 0 and int(etas[id]["t"][r]) == 0 and not _hold(cx, st, f, a):
					join.append(a)
			# The storm's chance with the kit the siege has built (docs/AI.md 12.1).
			var w := _storm_win(st, bs + join, r)
			var relief := _relief_near6(st, f, r)
			var starving := int(sg["supply"]) <= 0
			var kn := CP.of(st, f)
			var storm := w >= _thr(st, kn, CP.ATTACK_WIN) or (starving and not relief.is_empty())
			if storm and not (starving and not relief.is_empty()) and not no_buildup \
					and gun_units(bs + join) < siege_guns_want(st, f, r) and int(sg["held"]) < CBattle.RAM_TURNS:
				storm = false  # (docs/AI.md 75: no guns enough and no ram yet: it sits and starves them)
				CP.count(CP.C_SIEGE_WAIT, f)
			if not storm and kn[CP.SK_STORM_RELIEF_WIN] > 0 and w >= _thr(st, kn, CP.SK_STORM_RELIEF_WIN) \
					and _relief_soon(st, f, r):
				# Skilled (4.6): storm before a relief that arrives next turn.
				storm = true
				CP.count(CP.C_SK_STORM_RELIEF, f)
			if storm and CData.TEETH_AI != 0 and relief.is_empty() and _starve_cheaper(st, bs + join, r):
				storm = false  # (walls with teeth, docs/AI.md 88: starving it costs fewer men than the storm)
				CP.count(CP.C_STARVE_PREF, f)
			var lift := false
			if not storm and not relief.is_empty() and _sum(relief) > _sum(bs + join):
				var ro := CBattle.odds(st, relief + CRules.besieged_armies(st, r), bs + join, r, false, 0)
				lift = int(ro["win"]) >= _thr_foe(st, kn, CP.LIFT_WIN)
			# (Walls with teeth, docs/AI.md 88) A siege that starves a garrison with no army inside is held until the town
			# gives in (the stores are out and the garrison falls SIEGE_STARVE_PCT a turn), unless a relief comes.
			var starving_out := CData.TEETH_AI != 0 and starving and relief.is_empty() \
					and CRules.besieged_armies(st, r).is_empty() and int(st["regions"][r]["gar"]) > 0
			if starving_out and not storm:
				CP.count(CP.C_STARVE_HOLD, f)
			if not storm and not lift and not starving_out and int(sg["held"]) >= CState.siege_supply(st, r) + kn[CP.SIEGE_PATIENCE]:
				storm = w >= _thr(st, kn, CP.SIEGE_ASSAULT_WIN)
				lift = not storm
				if storm and w < 50:
					CP.count(CP.C_BAD_ODDS, f)
			if CP.log_on:
				CP.note(st, {"k": "storm" if storm else ("lift" if lift else "hold"), "f": f, "t": r, "win": w, "go": 1 if storm else 0})
			if lift:
				for a in bs:
					if int(a["f"]) != f or int(a["busy"]) != 0 or int(a["moved"]) != 0 or not etas.has(int(a["id"])):
						continue
					var back := _way_home6(st, f, a, sg, etas[int(a["id"])])
					if back >= 0:
						used[int(a["id"])] = 1
						_go(out, a, _toward(st, f, a, CState.field_cell(back), cx), f, CData.MODE_SIEGE)
				continue
			for a in join:
				used[int(a["id"])] = 1
				_go(out, a, site, f, CData.MODE_ASSAULT if storm else CData.MODE_SIEGE)
			for a in bs:
				used[int(a["id"])] = 1
			if storm and join.is_empty():
				CRules.order_assault(st, f, r)
		elif o == f:
			var bs2 := CRules.besiegers(st, r)
			var inside := CRules.besieged_armies(st, r)
			var so := CBattle.odds(st, inside, bs2, r, false, 0)
			if not inside.is_empty() and int(so["win"]) >= _thr(st, CP.of(st, f), CP.ATTACK_WIN):
				CRules.order_sally(st, f, r)
				continue
			var rel: Array = []
			for a in free:
				if CP.of(st, f)[CP.RELIEVE] == 0:
					break  # never relieves
				var id := int(a["id"])
				if not used.has(id) and CRules.siege_role(st, a) == 0 and int(etas[id]["t"][r]) == 0 \
						and CState.stance(a) != CData.ST_FORCED:
					rel.append(a)
			if rel.is_empty():
				continue
			var ro2 := CBattle.odds(st, rel + inside, bs2, r, false, 0)
			if int(ro2["win"]) >= _thr(st, CP.of(st, f), CP.RELIEF_WIN):
				for a in rel:
					used[int(a["id"])] = 1
					_go(out, a, site, f, CData.MODE_SIEGE)


## (Walls with teeth, docs/AI.md 88) Starving besieged region r out costs besiegers `att` fewer men than storming it now:
## a garrison with no army inside (CRules.siege_info: its turns to give in, at most STARVE_MAX_TURNS), the camp's loss
## until then (SIEGE_CAMP_PCT a turn while the stores last, SIEGE_BESIEGER_PCT after) plus STARVE_TURN_PCT a turn for
## the time it takes, against the formula's expected loss of the storm with the kit built so far (odds_of att_loss).
static var STARVE_TURN_PCT := 5  # (a static var so campaign_sim --starve-turn= can measure it)
const STARVE_MAX_TURNS := 10


static func _starve_cheaper(st: Dictionary, att: Array, r: int) -> bool:
	if att.is_empty() or not CRules.besieged_armies(st, r).is_empty():
		return false
	var info := CRules.siege_info(st, r)
	var turns := int(info.get("starve_turns", -1))
	if turns < 0 or turns > STARVE_MAX_TURNS:
		return false
	var stores := mini(int(info["stores"]), turns)
	var camp := stores * CData.SIEGE_CAMP_PCT + (turns - stores) * CData.SIEGE_BESIEGER_PCT + turns * STARVE_TURN_PCT
	var kit := CBattle.kit_of(st, {"kind": "assault", "r": r})
	var s := CBattle.strengths(st, att, CRules.besieged_armies(st, r), r, true, -2, kit)
	return camp < int(CBattle.odds_of(int(s[0]), int(s[1]))["att_loss"])


## Armies of region r's owner's side (at war with f) near r: in the field
## within reach of its settlement this turn.
static func _relief_near6(st: Dictionary, f: int, r: int) -> Array:
	var o := CState.owner(st, r)
	var out: Array = []
	if o < 0:
		return out
	for a in st["armies"]:
		if CState.friendly(st, int(a["f"]), o) and CState.at_war(st, f, int(a["f"])) and int(a["busy"]) == 0 \
				and CRules.siege_role(st, a) == 0 and not CRules.inside(st, a) and eta(st, a, r) == 0:
			out.append(a)
	return out


static func _way_home6(st: Dictionary, f: int, a: Dictionary, sg: Dictionary, et: Dictionary) -> int:
	var o := CRules._siege_origin(sg, int(a["id"]))
	if o >= 0 and CState.friendly(st, f, CState.owner(st, o)) and CState.siege_at(st, o).is_empty() \
			and int(et["t"][o]) < CRules.INF:
		return o
	var best := -1
	for n in CData.region_count():
		if not CState.friendly(st, f, CState.owner(st, n)) or not CState.siege_at(st, n).is_empty() or int(et["t"][n]) >= CRules.INF:
			continue
		if best < 0 or int(et["t"][n]) < int(et["t"][best]) or (int(et["t"][n]) == int(et["t"][best]) and n < best):
			best = n
	return best


## Enemy armies in the field are attacked by the free armies that reach
## them this turn (an estimate: HUNT_COST points a cell on the straight
## line) when those armies' odds reach HUNT_WIN % (RELIEF_WIN % in our own
## lands); nearest first.
static func _hunt(st: Dictionary, f: int, free: Array, used: Dictionary, out: Array, cx: Dictionary) -> void:
	var kn := CP.of(st, f)
	var hunt_cost := kn[CP.HUNT_COST]
	var hunt_slack := kn[CP.HUNT_SLACK]
	for e in st["armies"]:
		if int(e["busy"]) != 0 or not CState.at_war(st, f, int(e["f"])) or CRules.inside(st, e) or CRules.siege_role(st, e) == 2 \
				or _shield(st, f, int(e["r"])) or tutorial_shield(st, int(e["f"])):
			continue
		var ec := CState.cell(e)
		var go: Array = []
		for a in free:
			var id := int(a["id"])
			if used.has(id) or CRules.siege_role(st, a) != 0 or _hold(cx, st, f, a):
				continue
			if int(CData.REGIONS[int(a["r"])]["land"]) != int(CData.REGIONS[int(e["r"])]["land"]):
				continue  # not across the sea
			if CGrid.octile(CState.cell(a), ec) * hunt_cost / 10 + hunt_slack <= CState.max_mp6(_default_of(a)):
				go.append(a)
		if go.is_empty():
			continue
		var od := CBattle.odds(st, go, [e], int(e["r"]), false, -1)
		var need := _thr(st, kn, CP.RELIEF_WIN if CState.owner(st, int(e["r"])) == f else CP.HUNT_WIN)
		if kn[CP.SK_SUPPORT] != 0:
			# Skilled: the target's friends within support range of its cell
			# join the battle (the rules' _support6): count them.
			var alone_win := int(od["win"])
			od = CBattle.odds(st, go, [e] + _supporters(st, f, e), int(e["r"]), false, -1)
			if kn[CP.SK_HUNT_WIN] > 0 and CState.owner(st, int(e["r"])) != f:
				need = _thr(st, kn, CP.SK_HUNT_WIN)
			var relief := _relief_of_ours(st, f, e)
			if relief and kn[CP.SK_INTERCEPT_WIN] > 0:
				need = mini(need, _thr(st, kn, CP.SK_INTERCEPT_WIN))  # 4.6: intercept the relief in the field
			if int(od["win"]) < need:
				if alone_win >= need:
					CP.count(CP.C_SK_HUNT_DECLINED, f)
				if CP.log_on:
					CP.note(st, {"k": "hunt_refused", "f": f, "t": int(e["r"]), "win": int(od["win"]), "go": 0})
				continue
			if int(od["att"]) >= 2 * int(od["def"]):
				CP.count(CP.C_SK_TWO_TO_ONE, f)
			if relief:
				CP.count(CP.C_SK_INTERCEPT, f)
		if int(od["win"]) < need:
			if CP.log_on:
				CP.note(st, {"k": "hunt_refused", "f": f, "t": int(e["r"]), "win": int(od["win"]), "go": 0})
			continue
		if CP.log_on:
			CP.note(st, {"k": "hunt", "f": f, "t": int(e["r"]), "win": int(od["win"]), "go": 1, "e": int(e["id"])})
		for a in go:
			used[int(a["id"])] = 1
			_go(out, a, ec, f, CData.MODE_SIEGE, int(e["id"]))


## Skilled: the armies of e's side (at war with f) that would join a battle
## on e's cell as support (the rules' _support6: in the field, not in a
## battle or a siege, not on a forced march, within their support radius).
static func _supporters(st: Dictionary, f: int, e: Dictionary) -> Array:
	var out: Array = []
	var ec := CState.cell(e)
	var ef := int(e["f"])
	for d in st["armies"]:
		if int(d["id"]) == int(e["id"]) or int(d["busy"]) != 0 or not CState.friendly(st, int(d["f"]), ef) \
				or not CState.at_war(st, f, int(d["f"])):
			continue
		if absi(int(d["x"]) - CGrid.cx(ec)) > CData.SUPPORT + 2 or absi(int(d["y"]) - CGrid.cy(ec)) > CData.SUPPORT + 2:
			continue
		if CState.stance(d) == CData.ST_FORCED or CRules.inside(st, d) or CRules.siege_role(st, d) != 0:
			continue
		if CGrid.within(ec, CState.cell(d), CRules.support_r(d)):
			out.append(d)
	return out


## Skilled: enemy army e can reach, within a turn, a city of its side that
## our side besieges (a relief).
static func _relief_of_ours(st: Dictionary, f: int, e: Dictionary) -> bool:
	for sg in st["sieges"]:
		var r := int(sg["r"])
		if CState.friendly(st, f, int(sg["f"])) and CState.friendly(st, int(e["f"]), CState.owner(st, r)) and eta(st, e, r) <= 1:
			return true
	return false


## Skilled (4.10): strength of the field armies of region t's owner's side
## (at war with f, not in region t: those are in its defence) that reach
## t's settlement within a turn by the static distance fields; per region,
## computed once a turn (cx "rdef").
static func _reach_def(st: Dictionary, f: int, cx: Dictionary, t: int) -> int:
	if not cx.has("rdef"):
		var n := CData.region_count()
		var by_f: Array = []  # per faction g: per region, strength of g's armies reaching it
		for g in CState.nf():
			var row: Array[int] = []
			row.resize(n)
			row.fill(0)
			by_f.append(row)
		for e in st["armies"]:
			var g := int(e["f"])
			if int(e["busy"]) != 0 or not CState.at_war(st, f, g) or CRules.inside(st, e) or CRules.siege_role(st, e) != 0:
				continue
			var s := CState.strength(e)
			var full := CState.max_mp6(_default_of(e))
			var c := CState.cell(e)
			var row: Array[int] = by_f[g]
			var sf := _sf_of(st, e)
			for r in n:
				if r == int(e["r"]):
					continue
				var dd: int = (sf[r] as PackedInt32Array)[c]
				if dd < CGrid.INF and dd - int(_site_cost[r]) <= full:
					row[r] += s
		cx["rdef"] = by_f
	var o := CState.owner(st, t)
	if o < 0:
		return 0
	var out := 0
	for g in CState.nf():
		if CState.friendly(st, g, o) and CState.at_war(st, f, g):
			out += int((cx["rdef"][g] as Array)[t])
	return out


## Skilled (4.9, 4.10): the enemy armies (at war with f, in the field) as
## [cell, strength, points a turn, land] for _danger: where they can strike
## next turn, by the same estimate the hunters use.
static func _foes6(st: Dictionary, f: int) -> Array:
	var out: Array = []
	for e in st["armies"]:
		if int(e["busy"]) != 0 or not CState.at_war(st, f, int(e["f"])) or CRules.siege_role(st, e) == 2:
			continue
		out.append([CState.cell(e), CState.strength(e), CState.max_mp6(_default_of(e)), int(CData.REGIONS[int(e["r"])]["land"])])
	return out


## Skilled: the attacker's chance (%) if every enemy army that can reach cell
## c next turn attacked an army of ours standing there with strength `mine`
## (its stance counted), joined by our armies within support range of c
## (not those in `skip`: ids). 0 when no enemy reaches it.
static func _danger(st: Dictionary, f: int, c: int, mine: int, foes: Array, skip: Dictionary, kn: PackedInt32Array) -> int:
	var land := int(CData.REGIONS[CGrid.region(c)]["land"]) if CGrid.region(c) >= 0 else -1
	var att := 0
	for e in foes:
		if int(e[3]) == land and CGrid.octile(int(e[0]), c) * kn[CP.HUNT_COST] / 10 + kn[CP.HUNT_SLACK] <= int(e[2]):
			att += int(e[1])
	if att == 0:
		return 0
	var def := mine
	for a in CState.armies_of(st, f):
		if skip.has(int(a["id"])) or int(a["busy"]) != 0 or CRules.inside(st, a) or CRules.siege_role(st, a) != 0 \
				or CState.stance(a) == CData.ST_FORCED:
			continue
		if CGrid.within(c, CState.cell(a), CRules.support_r(a)):
			def += CState.strength(a) * CBattle._stance_pct(a, true) / 100
	return int(CBattle.odds_of(att, def)["win"])


## Skilled: free armies the enemy could attack next turn at SK_SAFE_WIN %
## or better fall back, this turn, to where the odds are lowest: a friendly
## region's field cell or one of our armies (support), among those they
## reach this turn. Armies holding a threatened city stay (SK_SAFE_HOLD 0)
## or fall back too (1).
static func _fall_back(st: Dictionary, f: int, free: Array, etas: Dictionary, used: Dictionary, out: Array, cx: Dictionary) -> void:
	var kn := CP.of(st, f)
	var foes := _foes6(st, f)
	if foes.is_empty():
		return
	for a in free:
		var id := int(a["id"])
		if used.has(id) or CRules.siege_role(st, a) != 0 or CRules.inside(st, a):
			continue
		if kn[CP.SK_SAFE_HOLD] == 0 and _hold(cx, st, f, a):
			continue
		var skip := {id: 1}
		var s := _str(cx, a)
		var now := _danger(st, f, CState.cell(a), s * CBattle._stance_pct(a, true) / 100, foes, skip, kn)
		if kn[CP.VET_CARE] > 0:
			now = 100 - _care_win(kn, a, 100 - now)  # (veterancy: a levelled army is risked less)
		if now < _thr_foe(st, kn, CP.SK_SAFE_WIN):
			continue
		var full := CState.max_mp6(_default_of(a))
		var best := -1
		var best_w := now
		var cands: Array[int] = []
		var et: Array = etas[id]["t"]
		for r in CData.region_count():
			if int(et[r]) == 0 and CState.friendly(st, f, CState.owner(st, r)) and CState.siege_at(st, r).is_empty():
				cands.append(CState.field_cell(r))
		for b in CState.armies_of(st, f):
			if int(b["id"]) != id and int(b["busy"]) == 0 and not CRules.inside(st, b) \
					and CGrid.octile(CState.cell(a), CState.cell(b)) * kn[CP.HUNT_COST] / 10 <= full:
				cands.append(CState.cell(b))
		var zm := _zm_of(st, f, a, cx)  # (2026-11-02: inside the zones it stands in, as its march may go)
		for c in cands:
			if zm[c] != 0:
				continue
			var w := _danger(st, f, c, s, foes, skip, kn)
			if w < best_w:
				best_w = w
				best = c
		if best < 0 or best_w + kn[CP.SK_SAFE_GAIN] > now:
			continue
		used[id] = 1
		CP.count(CP.C_SK_FALLBACK, f)
		_go(out, a, best, f, CData.MODE_SIEGE)


## Skilled: an army of the owner's side of besieged region r (at war with
## f, in the field) reaches its settlement within a turn.
static func _relief_soon(st: Dictionary, f: int, r: int) -> bool:
	var o := CState.owner(st, r)
	if o < 0:
		return false
	for a in st["armies"]:
		if CState.friendly(st, int(a["f"]), o) and CState.at_war(st, f, int(a["f"])) and int(a["busy"]) == 0 \
				and CRules.siege_role(st, a) == 0 and not CRules.inside(st, a) and eta(st, a, r) <= 1:
			return true
	return false


## Skilled (4.2): the preferred mix weighted toward what beats the enemies'
## armies (at war): spears (or pikes) against cavalry-heavy enemies,
## missiles against light foot. Lines the faction does not field are not
## added.
static func _counter_mix(st: Dictionary, f: int, mix: Dictionary, kn: PackedInt32Array) -> Dictionary:
	var n := 0
	var cav := 0
	var light := 0
	for a in st["armies"]:
		if not CState.at_war(st, f, int(a["f"])):
			continue
		for u in a["units"]:
			var line := UT.line_of(CState.unit_type(u))
			n += 1
			if line == "cav":
				cav += 1
			elif line == "light":
				light += 1
	if n == 0:
		return mix
	var out := mix.duplicate()
	if cav * 100 >= n * kn[CP.SK_COUNTER_SHARE]:
		for line in ["spear", "pike"]:
			if out.has(line):
				out[line] = int(out[line]) + kn[CP.SK_COUNTER_MIX]
				break
	if light * 100 >= n * kn[CP.SK_COUNTER_SHARE]:
		for line in ["archer", "javelin"]:
			if out.has(line):
				out[line] = int(out[line]) + kn[CP.SK_COUNTER_MIX] / 2
	return out


## Skilled: the spare armies (nothing else to do this turn) gather on our
## strongest army when they reach it within SK_RALLY turns: they march to
## merge into it while the two fit in one army, else to stand by it (within
## support range). Our strongest army: not in a battle or a siege.
static func _rally(st: Dictionary, f: int, free: Array, used: Dictionary, out: Array, cx: Dictionary) -> void:
	var kn := CP.of(st, f)
	var main: Dictionary = {}
	for a in CState.armies_of(st, f):
		if int(a["busy"]) != 0 or CRules.siege_role(st, a) != 0:
			continue
		if main.is_empty() or _str(cx, a) > _str(cx, main):
			main = a
	if main.is_empty():
		return
	var mid := int(main["id"])
	var mc := CState.cell(main)
	var room := CData.ARMY_MAX - CState.unit_count(main) - CRules.queued_into(st, mid)
	for a in free:
		var id := int(a["id"])
		if id == mid or used.has(id) or CRules.siege_role(st, a) != 0 or _hold(cx, st, f, a):
			continue
		var c := CState.cell(a)
		if int(CData.REGIONS[int(a["r"])]["land"]) != int(CData.REGIONS[int(main["r"])]["land"]):
			continue
		var full := CState.max_mp6(_default_of(a))
		if CGrid.octile(c, mc) * kn[CP.HUNT_COST] / 10 > kn[CP.SK_RALLY] * full:
			continue
		if CState.unit_count(a) <= room:
			room -= CState.unit_count(a)
			used[id] = 1
			CP.count(CP.C_SK_MERGE, f)
			out.append([id, mc, f, CData.MODE_SIEGE, 0, -1, mid])
		elif CGrid.within(mc, c, CData.SUPPORT - 1):
			used[id] = 1  # already standing by it
		else:
			used[id] = 1
			CP.count(CP.C_SK_RALLY, f)
			_go(out, a, _toward(st, f, a, mc, cx), f, CData.MODE_SIEGE)


## One raid a turn: a free army marches to the camp of a rich enemy region
## it reaches this turn (no enemy army there, none near that outmatches
## it) in the raiding stance.
static func _raid6(st: Dictionary, f: int, free: Array, etas: Dictionary, used: Dictionary, out: Array, cx: Dictionary,
		want: Dictionary) -> void:
	var best_a: Dictionary = {}
	var best_t := -1
	var best_v := 0
	var raid_w := CP.of(st, f)[CP.RAID_WEALTH]
	for a in free:
		var id := int(a["id"])
		if used.has(id) or CRules.siege_role(st, a) != 0 or _hold(cx, st, f, a):
			continue
		var et: Array = etas[id]["t"]
		for t in CData.region_count():
			if int(et[t]) != 0:
				continue
			var o := CState.owner(st, t)
			if o < 0 or not CState.at_war(st, f, o) or int(CData.REGIONS[t]["wealth"]) < raid_w:
				continue
			if not CState.siege_at(st, t).is_empty() or not CState.battle_at(st, t).is_empty() or CRules.raider(st, t) >= 0 \
					or _shield(st, f, t):
				continue
			if int(cx["foe"][t]) != 0 or int(cx["thr"][t]) > _str(cx, a):
				continue
			var v := CRules.region_income(st, t)
			if v > best_v:
				best_v = v
				best_t = t
				best_a = a
	if best_t >= 0:
		used[int(best_a["id"])] = 1
		want[int(best_a["id"])] = CData.ST_RAID
		_go(out, best_a, CGrid.camp(best_t), f, CData.MODE_SIEGE)
	if CP.of(st, f)[CP.AMPHIB_BAND] != 0 and CData.ships_on():
		# (docs/AI.md 34) Each free band raids too: the richest region at war
		# it reaches this turn (by the coastal water) that no army threatens
		# beyond its strength, one raider a region.
		var taken := {best_t: 1}
		for a in free:
			var id := int(a["id"])
			if used.has(id) or CRules.siege_role(st, a) != 0 or not CRules.amphibious(st, a) or _hold(cx, st, f, a):
				continue
			var et: Array = etas[id]["t"]
			var bt := -1
			var bv := 0
			for t in CData.region_count():
				if int(et[t]) != 0:
					continue
				var o := CState.owner(st, t)
				if o < 0 or not CState.at_war(st, f, o) or int(CData.REGIONS[t]["wealth"]) < raid_w or taken.has(t):
					continue
				if not CState.siege_at(st, t).is_empty() or not CState.battle_at(st, t).is_empty() or CRules.raider(st, t) >= 0 \
						or _shield(st, f, t):
					continue
				if int(cx["foe"][t]) != 0 or int(cx["thr"][t]) > _str(cx, a):
					continue
				var v := CRules.region_income(st, t)
				if v > bv:
					bv = v
					bt = t
			if bt >= 0:
				used[id] = 1
				want[id] = CData.ST_RAID
				_go(out, a, CGrid.camp(bt), f, CData.MODE_SIEGE)
				taken[bt] = 1
	# Raiders already in place keep raiding while it is safe.
	for a in free:
		var id := int(a["id"])
		if used.has(id) or CState.stance(a) != CData.ST_RAID:
			continue
		var r := int(a["r"])
		var o := CState.owner(st, r)
		if o >= 0 and CState.at_war(st, f, o) and CState.siege_at(st, r).is_empty() and int(cx["thr"][r]) <= _str(cx, a) \
				and not _shield(st, f, r):
			used[id] = 1
			want[id] = CData.ST_RAID


## Screens: a threatened city of ours without a field army next to it gets
## the strongest free army that can match SCREEN_PCT of the threat; it
## stands in the field next to the city (its zone covers the approaches),
## on a forced march if that brings it there this turn.
## The threat a screen or a stance answers in region r: cx "thr", without
## the landing threat ("sea") unless SEA_SCREEN (cx "sea_screen").
static func _thr_screen(cx: Dictionary, r: int) -> int:
	var t := int(cx["thr"][r])
	if not cx.has("sea_screen") and cx.has("sea") and not (cx["sea"] as Array).is_empty():
		t -= int(cx["sea"][r])
	return t


static func _screen6(st: Dictionary, f: int, free: Array, etas: Dictionary, used: Dictionary, out: Array, cx: Dictionary,
		want: Dictionary) -> void:
	var kn := CP.of(st, f)
	var screen_win := _thr(st, kn, CP.SCREEN_WIN)
	var near := kn[CP.SCREEN_NEAR]
	for r in CState.regions_of(st, f):
		if not CState.siege_at(st, r).is_empty() or not CState.battle_at(st, r).is_empty():
			continue
		var thr := _thr_screen(cx, r)
		if thr == 0:
			continue
		var site := CGrid.site(r)
		var guarded := false
		for a in st["armies"]:
			if int(a["f"]) == f and not CRules.inside(st, a) and CGrid.cheb(CState.cell(a), site) <= near:
				guarded = true
		if guarded:
			continue
		var best: Dictionary = {}
		var forced := false
		for a in free:
			if kn[CP.SCREENS] == 0:
				break  # no screens at this level
			var id := int(a["id"])
			if used.has(id) or CRules.siege_role(st, a) != 0 or _care_win(kn, a, _stand_win(thr, _str(cx, a))) < screen_win or _hold(cx, st, f, a):
				continue
			var tt := int(etas[id]["t"][r])
			var fz := false
			if tt != 0:
				if tt == kn[CP.FORCED_HELP] and eta(st, a, r, CState.max_mp6({"units": a["units"], "stance": CData.ST_FORCED})) == 0:
					fz = true
				else:
					continue
			if best.is_empty() or _str(cx, a) > _str(cx, best):
				best = a
				forced = fz
		if not best.is_empty():
			used[int(best["id"])] = 1
			if forced:
				want[int(best["id"])] = CData.ST_FORCED
			_go(out, best, CState.field_cell(r), f, CData.MODE_SIEGE)
		elif CState.armies_in(st, r).is_empty():
			CP.count(CP.C_EMPTY_CITY, f)


## Stances of the armies that stay: in a threatened region of ours, inside
## the walls when far outmatched (they march onto the settlement), else
## fortified; elsewhere the default.
static func _stances6(st: Dictionary, f: int, free: Array, used: Dictionary, cx: Dictionary, want: Dictionary, out: Array) -> void:
	var shelter := _thr(st, CP.of(st, f), CP.SHELTER_WIN)
	for a in free:
		var id := int(a["id"])
		if used.has(id) or CRules.siege_role(st, a) != 0:
			continue
		var r := int(a["r"])
		if CState.owner(st, r) != f:
			continue
		var thr := _thr_screen(cx, r)
		if thr == 0:
			continue
		var mine := 0
		for b in free:
			if int(b["r"]) == r and not used.has(int(b["id"])):
				mine += _str(cx, b)
		if _care_win(CP.of(st, f), a, _stand_win(thr, mine)) < shelter and not CRules.inside(st, a):
			used[id] = 1
			_go(out, a, CGrid.site(r), f, CData.MODE_SIEGE)  # into the walls
			continue
		want[id] = CData.ST_FORTIFY if not CRules.inside(st, a) else CData.ST_DEFAULT
