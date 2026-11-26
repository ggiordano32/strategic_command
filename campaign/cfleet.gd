extends RefCounted
## Fleets on the campaign map (N1, West pack only: CData.ships_on(); docs/
## CAMPAIGN.md "Fleets (N1)"). A fleet is a piece on the sea cells of the nav
## grid with the overworld's movement: paths of cells, a reach a turn by its
## slowest ship and its heading against the map's wind (downwind farther,
## upwind shorter: integer step costs per direction). Armies board a fleet in
## port or on a coast cell beside it, sail with it and land on a coast cell
## (the landing ends their turn). Enemy fleets at war that come within
## FLEET_ZONE cells meet in a sea battle, auto-resolved at once by a
## deterministic formula (guns x hull x crew with the state's RNG; real-time
## sea battles are N3). Same discipline as the rest of campaign/: integers,
## the state's RNG, arrays in index order, no Nodes.
##
## State (only in a pack with ships; a Rome state never has these keys):
##   fleets [{id, f, x, y (its sea cell), ships [{t: ship key, h: hull %,
##     c: crew %}], carry [army dicts aboard, whole: they leave "armies"
##     while at sea], moved (0/1 this turn); optional dest_x, dest_y, tgt
##     (a stored voyage: the cell, or the enemy fleet it chases), land (1:
##     land the troops on arriving at dest, a coast cell), join (the id of
##     another fleet of the faction it sails to merge into; dest_x / dest_y
##     are that fleet's cell, refreshed every turn), job (AI: the army
##     id it is fetching; "in": r (Docking, 2026-10-23: the fleet lies docked
##     in region r's port, on dock(r); "dk": r on a stored voyage: dock there on
##     arriving)}] sorted by id,
##   next_fleet, regions[r]["sq"] [ship keys] (ordered this turn, launched
##   at the end of it; one kind, or a batch of a kind whose row has "launch" > 1
##   (war canoes: 4 a turn); ship_check), stats["sea_battles"]. An army's
##   optional dest_fleet (a march with "fleet": boards that fleet on arriving,
##   board_on_arrival after the players' moves; event board_missed if the march
##   ends without boarding).
## Orders (crules.apply_order): ship {r, ship}, embark {army, fleet}, land
## {fleet, army (-1 all), x, y}, fraid {fleet, lane} / fblockade {fleet, r}
## (lanes: a voyage to the lane's / the harbour's station, kept till it gets
## there; campaign/csea.gd), fmove {fleet, x, y, tgt?, persist?} (a
## land cell: sail beside it and land everything aboard on arriving; tgt =
## one of the faction's own fleets: sail beside it and merge into it, kept
## from turn to turn until it does), fmerge {fleet, into} (at once, within
## a cell), fcancel {fleet}, scuttle {fleet, ship}, fdock {fleet, r} (a
## station order like fblockade: sail to port r's dock and dock there; at
## the dock already it docks at once), fundock {fleet} (cast off). A docked
## fleet has no zone, fights nothing, is sheltered from storms and repaired
## by the yard; any voyage casts it off (docs/design/sea.md "Docking").
## Hooks for N2 (trade, blockades, the flota, pirates) are the docks and
## harbours per region, the pirates' capture share and the sea battle event.
## N3a: a sea battle with a human faction in it is pending (a battle record
## with "sea": 1, its fleets "busy" until it is resolved: they neither sail,
## nor fight another battle, nor meet a storm), fought in real time
## (campaign/cseabattle.gd, sim/sea_sim.gd) or auto-resolved by the formula,
## and written back by apply_sea; AI-only sea battles resolve at once.
## (2026-11-02) A landing is contested: troops landing in a region whose port
## holds a docked fleet at war with them (landing_defenders), or whose every
## approach lies in such a fleet's zone, meet it in a sea battle first
## (_contest; an AI defender may stay behind the mole by its sortie odds,
## CAIFleet.fights_landing); they land only if the landing side wins (at once,
## or after the pending battle: the battle's "land" [fleet, cell], apply_sea).
## A fleet docked in a port that falls puts to sea (take_docked) unless no
## open water is left to it.
## (2026-11-05) Support the shore (docs/design/campaign_rules.md "Support the
## shore (as built, 2026-11-05)"): a fleet off a port town keeps a choice to
## take part in the land battle for it this turn and next ("sh" [region, the
## turn]: the defender's third choice at a contested landing, the AI's below
## the sortie odds, an attacker's transports after their landing, any fleet by
## the fshore order); the battle records its ships ("shore", mark_shore), the
## battle sim puts them on the water (their guns, their landing parties), and
## apply_shore takes the crews lost and the hulls battered. A fleet that lands troops is seen by the landed
## region's owner (its "lw" [turn, faction, cell], campaign/csight.gd) the
## turn it lands and the next.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CWeather := preload("res://campaign/cweather.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const UT := preload("res://sim/unit_types.gd")
const Scenarios := preload("res://sim/scenarios.gd")

const INF := 1 << 30
## A fleet's zone (cells, the circle of CGrid.within): an enemy fleet at war
## stepping into it fights it; paths avoid it unless it is the target.
const FLEET_ZONE := 2
## (2026-11-05) The outcome mode of a contested landing's pending sea battle
## the defender declined (can_stand_off, apply_sea).
const STAND_OFF := "standoff"
## (2026-11-05) The outcome mode of a contested landing's pending sea battle
## the defender answered by supporting the shore (apply_sea: as a stand-off, and
## the fleets back in port keep "sh" for the land battle that follows).
const SUPPORT := "support"
## Support the shore: a fleet within this many cells of a port town's site
## supports the battle for it; at most SHORE_MAX ships a side take part; the
## auto-resolve counts a side's supporting ships at SHORE_GUN_STR a gun pair
## (the landed naval guns' price a gun) and their landing parties at their
## row's value a man, at most SHORE_CAP_PCT % of the side's own strength; a gun
## deck battered to silence costs the hull SHORE_HULL_PCT % (in proportion to
## the hits taken); hull and crew never below SHORE_FLOOR % from it.
const SHORE_CELLS := 4
const SHORE_MAX := 6
const SHORE_GUN_STR := 200
const SHORE_CAP_PCT := 10
const SHORE_HULL_PCT := 40
const SHORE_FLOOR := 5
## A harbour (the coast cell ships are built and boarded at) is at most this
## far (Chebyshev) from the settlement (2026-10-23: 2, was 4, which made inland
## towns ports); a pack's ships script may set its own HARBOUR_MAX and a
## Dictionary HARBOUR_FAR {region key: max distance} for a real port whose site
## sits back from the water (read by key only).
const HARBOUR_MAX := 1
## Turns a voyage is searched ahead (players' stored voyages).
const MAX_TURNS := 12
const MAX_NODES := 8000
## In port (within PORT_CELLS of an own harbour): repairs a turn (hull and
## crew %), + REPAIR_YARD a Shipyard level; at sea crew is lost to scurvy.
const PORT_CELLS := 2
const REPAIR := 15
const REPAIR_YARD := 10
const SCURVY := 2
const SCURVY_FLOOR := 40
## Sea battle formula (auto-resolve; fitted to the real-time battles in N3).
const ROLL_MIN := 85            # each side's roll: ROLL_MIN .. ROLL_MIN + ROLL_SPAN %
const ROLL_SPAN := 31
const LOSS_BASE := 20           # a losing ship is lost: LOSS_BASE + 2 x (winner's share - 50) %
const LOSS_MAX := 95
const CAPTURE_PCT := 25         # a lost ship is taken (not sunk) this often ...
const PIRATE_CAPTURE_PCT := 60  # ... by pirates (a faction with the "pirate" flag) this often
const TAKEN_PCT := 35           # a prize joins its captor at this hull and crew
const PORT_DEF_PCT := 110       # defenders in their own port: x this % ...
const PORT_WALL_PCT := 15       # ... + this % per walls level (shore batteries)
const RETREAT_R := 5
const DOCK_NONE := -1

static var _sea := PackedByteArray()     # 1: a sea cell of the open sea (the largest water body)
static var _cd := PackedByteArray()      # Chebyshev distance to land, capped at 3 (0 land)
static var _snb := PackedInt32Array()    # n * 8: sea neighbour or -1
static var _harb: Array[int] = []        # per region: the harbour (coast land cell) or -1
static var _dock: Array[int] = []        # per region: the dock (sea cell beside the harbour) or -1
static var _beach: Array[int] = []       # per region: the coast cell nearest the settlement (landings) or -1
static var _cost_w: Array[int] = []      # step cost per direction with the wind
static var _ccomp := PackedInt32Array()  # coastal water (within COASTAL_CELLS of land) component per sea cell, -1 other
static var _mlog: Array = []
static var _att_won := false  # the attackers won the last sea battle resolved (resolve / _apply_fought)


static func _rules() -> GDScript:
	return load("res://campaign/crules.gd")


## Trade, the flota and pirates (N2; it preloads this file).
static func _csea() -> GDScript:
	return load("res://campaign/csea.gd")


## Notorious captains (N2b; it preloads this file).
static func _capt() -> GDScript:
	return load("res://campaign/ccaptain.gd")


## The fleets' AI (a defender's choice to meet a landing; it preloads this file).
static func _ai_fleet() -> GDScript:
	return load("res://campaign/cai_fleet.gd")


## Treaties (the ship rows' "ally": cdip.gd ship_why).
static func _cdip() -> GDScript:
	return load("res://campaign/cdip.gd")


## The pack changed (CData.use_pack_script).
static func pack_reset() -> void:
	_sea = PackedByteArray()
	_cd = PackedByteArray()
	_snb = PackedInt32Array()
	_harb = []
	_dock = []
	_beach = []
	_cost_w = []
	_ccomp = PackedInt32Array()


# ------------------------------------------------------------ sea tables ---

static func ensure() -> void:
	if not _sea.is_empty() or not CData.ships_on():
		return
	var n := CGrid.count()
	var w := CGrid.width()
	var raw := PackedByteArray()
	raw.resize(n)
	for i in n:
		raw[i] = 1 if CGrid.region(i) == -1 else 0
	# Distance to land (Chebyshev, this grid's cells, capped at 3 old cells: CGrid.m(3)).
	_cd.resize(n)
	for i in n:
		if raw[i] == 0:
			_cd[i] = 0
			continue
		var x := i % w
		var y := i / w
		var d := CGrid.m(3)
		for r in range(1, CGrid.m(3)):
			var hit := false
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if maxi(absi(dx), absi(dy)) != r:
						continue
					var j := CGrid.at(x + dx, y + dy)
					if j >= 0 and raw[j] == 0:
						hit = true
			if hit:
				d = r
				break
		_cd[i] = d
	# Sea steps (8-connected; a diagonal needs one of its orthogonals at sea).
	var nb := PackedInt32Array()
	nb.resize(n * 8)
	nb.fill(-1)
	for i in n:
		if raw[i] == 0:
			continue
		var x := i % w
		var y := i / w
		for k in 8:
			var j := CGrid.at(x + CGrid.DX[k], y + CGrid.DY[k])
			if j < 0 or raw[j] == 0:
				continue
			if k % 2 == 1:
				var oa := CGrid.at(x + CGrid.DX[k], y)
				var ob := CGrid.at(x, y + CGrid.DY[k])
				if not ((oa >= 0 and raw[oa] != 0) or (ob >= 0 and raw[ob] != 0)):
					continue
			nb[i * 8 + k] = j
	# The open sea: the largest connected water (lakes and lagoons are not).
	var comp := PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var best := -1
	var best_n := 0
	var nc := 0
	for i in n:
		if raw[i] == 0 or comp[i] >= 0:
			continue
		var stack: Array[int] = [i]
		comp[i] = nc
		var cnt := 0
		while not stack.is_empty():
			var u: int = stack.pop_back()
			cnt += 1
			for k in 8:
				var v := nb[u * 8 + k]
				if v >= 0 and comp[v] < 0:
					comp[v] = nc
					stack.append(v)
		if cnt > best_n:
			best_n = cnt
			best = nc
		nc += 1
	_sea.resize(n)
	for i in n:
		_sea[i] = 1 if raw[i] != 0 and comp[i] == best else 0
	for i in n * 8:
		if nb[i] >= 0 and _sea[nb[i]] == 0:
			nb[i] = -1
	_snb = nb
	# Coastal water an amphibious army may paddle on (open sea within one cell of land).
	var wet := PackedByteArray()
	wet.resize(n)
	for i in n:
		wet[i] = 1 if _sea[i] != 0 and _cd[i] <= CGrid.m(1) else 0
	CGrid.set_wet(wet)
	# Harbours, docks and beaches.
	_harb = []
	_dock = []
	_beach = []
	var hmax := int(CData.ship_const("HARBOUR_MAX", HARBOUR_MAX))  # (old cells: x CGrid.s() below)
	var hfar: Dictionary = CData.ship_const("HARBOUR_FAR", {})
	for r in CData.region_count():
		var s := CGrid.site(r)
		var hb := -1
		var hd := INF
		for c in CGrid.cells_of(r):
			if _sea_next(c) < 0:
				continue
			var dd := CGrid.d2(c, s) + (1 << 20 if c == s else 0)  # (the settlement's own cell last)
			if dd < hd:
				hd = dd
				hb = c
		_beach.append(hb)
		var port := CGrid.port(r)
		if port >= 0 and _sea_next(port) >= 0:
			hb = port
		if hb >= 0 and CGrid.cheb(hb, s) > CGrid.m(int(hfar.get(str(CData.REGIONS[r]["key"]), hmax))):
			hb = -1
		_harb.append(hb)
		var dk := -1
		if hb >= 0:
			var bd := INF
			for k in 8:
				var j := CGrid.at(CGrid.cx(hb) + CGrid.DX[k], CGrid.cy(hb) + CGrid.DY[k])
				if j >= 0 and _sea[j] != 0 and CGrid.d2(j, s) < bd:
					bd = CGrid.d2(j, s)
					dk = j
		_dock.append(dk)
	# Step costs with the wind (per direction N, NE ... NW).
	var to_deg := (int(CData.ship_const("WIND_FROM_DEG", 90)) + 180) % 360
	var down := ((to_deg + 22) / 45) % 8
	var pct: Array = CData.ship_const("WIND_PCT", [100, 100, 100, 100, 100])
	# Coastal water's components (where canoes can go from where).
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))
	_ccomp.resize(n)
	_ccomp.fill(-1)
	var ncc := 0
	for i in n:
		if _sea[i] == 0 or _cd[i] > lim or _ccomp[i] >= 0:
			continue
		var stack2: Array[int] = [i]
		_ccomp[i] = ncc
		while not stack2.is_empty():
			var u: int = stack2.pop_back()
			for k in 8:
				var v := nb[u * 8 + k]
				if v >= 0 and _cd[v] <= lim and _ccomp[v] < 0:
					_ccomp[v] = ncc
					stack2.append(v)
		ncc += 1
	_cost_w = []
	for k in 8:
		var s2 := absi(k - down)
		s2 = mini(s2, 8 - s2)
		var base := 10 if k % 2 == 0 else 14
		_cost_w.append(base * 100 / int(pct[s2]))


## A sea cell of the open sea next to land cell c (-1 none; neighbour order).
static func _sea_next(c: int) -> int:
	for k in 8:
		var j := CGrid.at(CGrid.cx(c) + CGrid.DX[k], CGrid.cy(c) + CGrid.DY[k])
		if j >= 0 and _sea_raw(j):
			return j
	return -1


static func _sea_raw(c: int) -> bool:
	if not _sea.is_empty():
		return _sea[c] != 0
	return CGrid.region(c) == -1


## Cell c is open sea (where fleets sail).
static func is_sea(c: int) -> bool:
	ensure()
	return c >= 0 and c < _sea.size() and _sea[c] != 0


## Chebyshev distance from sea cell c to land (capped at 3; 0 on land).
static func coast_dist(c: int) -> int:
	ensure()
	return _cd[c] if c >= 0 and c < _cd.size() else 0


## Region r's harbour (the coast cell nearest its settlement, within
## HARBOUR_MAX of it), -1 inland.
static func harbour(r: int) -> int:
	ensure()
	return _harb[r] if r >= 0 and r < _harb.size() else -1


## The sea cell where region r's ships are launched and wait (-1 none).
static func dock(r: int) -> int:
	ensure()
	return _dock[r] if r >= 0 and r < _dock.size() else -1


## The coast cell of region r nearest its settlement, any distance (where a
## landing aims for that region), -1 landlocked.
static func beach(r: int) -> int:
	ensure()
	return _beach[r] if r >= 0 and r < _beach.size() else -1


## Army a is afloat: amphibious, standing on a coastal sea cell (it cannot
## attack or be attacked by armies, and an enemy fleet that sails within
## FLEET_ZONE of it sinks it: sink_afloat).
static func afloat(a: Dictionary) -> bool:
	ensure()
	return CGrid.is_wet(CState.cell(a))


## (The guided first campaign, cai.gd tutorial_shield) While the tutorial's shield holds (settings `tutorial` set,
## turn < `tutorial_turns`), a human's ships and an AI faction's do not meet at sea: neither fleet's zone blocks or
## turns the other's voyage into an attack (block_mask, zone_owner), a step or the end of the turn within the zone is no
## sea battle (execute_moves, sea_battle, end_of_turn) and a fleet sinks no afloat army of the other (sink_afloat).
## A human's explicit attack order on an AI fleet (the voyage's tgt) still fights. Humans against humans, AI against
## AI and every campaign without the setting: false.
static func spared(st: Dictionary, a: int, b: int) -> bool:
	var sets: Dictionary = st.get("settings", {})
	if int(sets.get("tutorial", 0)) == 0 or int(st["turn"]) >= int(sets.get("tutorial_turns", 10)):
		return false
	return CState.is_human(st, a) != CState.is_human(st, b)


## Fleet fl of faction f has sailed to sea cell c: every afloat army at war
## with f within FLEET_ZONE of it is destroyed (event "canoes_sunk"), armies
## in index order.
static func sink_afloat(st: Dictionary, f: int, c: int) -> void:
	var gone: Array = []
	for a in st["armies"]:
		if int(a["busy"]) != 0 or not afloat(a) or not CState.at_war(st, f, int(a["f"])) or spared(st, f, int(a["f"])):
			continue
		if CGrid.within_m(c, CState.cell(a), FLEET_ZONE):
			gone.append(a)
	for a in gone:
		var was: int = _rules().siege_of(st, a)
		_rules().event(st, {"k": "canoes_sunk", "f": int(a["f"]), "by": f, "army": int(a["id"]),
			"men": CState.men(a), "x": int(a["x"]), "y": int(a["y"])})
		st["armies"].erase(a)
		if was >= 0:
			_rules()._left_siege(st, was)


## A coastal fleet at sea cell a can reach cell b (sea, or land: a sea cell
## beside it) keeping to coastal water.
static func coastal_link(a: int, b: int) -> bool:
	ensure()
	if a < 0 or b < 0 or _ccomp[a] < 0:
		return false
	if is_sea(b):
		return _ccomp[b] == _ccomp[a]
	for k in 8:
		var j := CGrid.at(CGrid.cx(b) + CGrid.DX[k], CGrid.cy(b) + CGrid.DY[k])
		if j >= 0 and is_sea(j) and _ccomp[j] == _ccomp[a]:
			return true
	return false


## Step cost of direction k (0 N ... 7 NW) for a fleet with sails (wind) or rowed.
static func step_cost(k: int, wind: bool) -> int:
	ensure()
	if not wind:
		return 10 if k % 2 == 0 else 14
	return _cost_w[k]


# ----------------------------------------------------------- fleet facts ---

## The wind's pace % for direction k (WIND_PCT by the angle to the wind).
static func wind_pct(k: int) -> int:
	return (10 if k % 2 == 0 else 14) * 100 / maxi(step_cost(k, true), 1)


static func on(st: Dictionary) -> bool:
	return st.has("fleets")


static func fleets(st: Dictionary) -> Array:
	return st.get("fleets", [])


static func fleet(st: Dictionary, id: int) -> Dictionary:
	for fl in fleets(st):
		if int(fl["id"]) == id:
			return fl
	return {}


static func fleets_of(st: Dictionary, f: int) -> Array:
	var out: Array = []
	for fl in fleets(st):
		if int(fl["f"]) == f:
			out.append(fl)
	return out


static func cell(fl: Dictionary) -> int:
	return int(fl["y"]) * CGrid.width() + int(fl["x"])


static func place(fl: Dictionary, c: int) -> void:
	if fl.has("sh") and c != cell(fl):
		fl.erase("sh")  # (2026-11-05) sailing off: no longer supporting the shore
	fl["x"] = CGrid.cx(c)
	fl["y"] = CGrid.cy(c)


## Movement points a turn (the slowest ship's speed; the rows' speeds are written for 20 px cells: x CGrid.s(), the
## per-cell costs 10 / 14 stay).
static func speed(fl: Dictionary) -> int:
	var sp := INF
	for s in fl["ships"]:
		sp = mini(sp, int(CData.ship_row(str(s["t"])).get("speed", 0)))
	return 0 if sp >= INF else CGrid.m(sp)


## The fleet keeps to the coast (a coastal ship in it).
static func coastal(fl: Dictionary) -> bool:
	for s in fl["ships"]:
		if int(CData.ship_row(str(s["t"])).get("coastal", 0)) != 0:
			return true
	return false


## The fleet sails (a ship with sails in it: the wind sets its pace).
static func sails(fl: Dictionary) -> bool:
	for s in fl["ships"]:
		if int(CData.ship_row(str(s["t"])).get("oars", 0)) == 0:
			return true
	return false


## Army units it carries at most.
static func capacity(fl: Dictionary) -> int:
	var c := 0
	for s in fl["ships"]:
		c += int(CData.ship_row(str(s["t"])).get("cap", 0))
	return c


## Army units aboard.
static func carried_units(fl: Dictionary) -> int:
	var n := 0
	for a in fl["carry"]:
		n += CState.unit_count(a)
	return n


## A ship row's arms for the cards: "N guns", "rowed" (a galley: oars, ram and marines) or "no guns".
static func arms_text(row: Dictionary) -> String:
	if int(row.get("guns", 0)) > 0:
		return "%d guns" % int(row["guns"])
	return "rowed" if int(row.get("oars", 0)) != 0 else "no guns"


## The wind in words for the fleet hints: "the wind blows from the east, so westward is fast" (the pack's
## WIND_FROM_DEG; a galley's pace ignores it).
static func wind_words() -> String:
	var names := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	var from_deg := int(CData.ship_const("WIND_FROM_DEG", 90))
	var i := (from_deg + 22) / 45 % 8
	return "the wind blows from the %s, so %sward is fast" % [names[i], names[(i + 4) % 8]]


static func ship_power(s: Dictionary) -> int:
	var row := CData.ship_row(str(s["t"]))
	if row.is_empty():
		return 0
	var base := int(row["guns"]) * 10 + int(row["hull"]) + int(row["crew"]) / 5
	if row.has("power"):
		base = int(row["power"])  # (N3c) a fire ship's worth in a fight
	return base * (int(s["h"]) + int(s["c"])) / 200


## Fighting power of a fleet (guns x hull x crew; the formula's and the AI's).
static func power(fl: Dictionary) -> int:
	var p := 0
	for s in fl["ships"]:
		p += ship_power(s)
	return p


static func upkeep(st: Dictionary, f: int) -> int:
	var u := 0
	for fl in fleets(st):
		if int(fl["f"]) != f:
			continue
		if not fl.has("flota"):  # (the flota is the Crown's: no upkeep)
			for s in fl["ships"]:
				u += int(CData.ship_row(str(s["t"])).get("upkeep", 0))
		for a in fl["carry"]:
			for unit in a["units"]:
				u += CState.upkeep_of(CState.unit_type(unit))
	return u


## The fleet carrying army id ({} none).
static func carrier(st: Dictionary, id: int) -> Dictionary:
	for fl in fleets(st):
		for a in fl["carry"]:
			if int(a["id"]) == id:
				return fl
	return {}


## Region whose harbour the fleet lies in (within PORT_CELLS), owned by f
## (or friendly to it when `friendly`), -1 none (the lowest index).
static func port_of(st: Dictionary, fl: Dictionary, f: int, friendly: bool = false) -> int:
	var c := cell(fl)
	for r in CData.region_count():
		var hb := harbour(r)
		if hb < 0 or CGrid.cheb(c, hb) > CGrid.m(PORT_CELLS):
			continue
		var o := CState.owner(st, r)
		if o == f or (friendly and CState.friendly(st, f, o)):
			return r
	return -1


## (Docking) The region fleet fl lies docked in, -1 not docked.
static func docked(fl: Dictionary) -> int:
	return int(fl.get("in", DOCK_NONE))


## (Docking) Faction f may dock in region r's port: it has a dock and its owner
## is f, friendly to f, or (a pirate) f's marque patron.
static func can_dock(st: Dictionary, f: int, r: int) -> bool:
	if r < 0 or r >= CData.region_count() or dock(r) < 0:
		return false
	var o := CState.owner(st, r)
	if o < 0:
		return false
	return o == f or CState.friendly(st, f, o) or (_csea().pirate(f) and _csea().has_marque(st, f, o))


## (Docking) The lowest region whose dock is cell c and where f may dock, -1 none.
static func dock_region(st: Dictionary, f: int, c: int) -> int:
	for r in CData.region_count():
		if dock(r) == c and can_dock(st, f, r):
			return r
	return -1


## (Docking) Fleet fl docks in region r now.
static func dock_at(fl: Dictionary, r: int) -> void:
	fl["in"] = r


## (Docking) The fleets of faction f docked in region r (in id order).
static func docked_in(st: Dictionary, r: int, f: int = -1) -> Array:
	var out: Array = []
	for fl in fleets(st):
		if docked(fl) == r and (f < 0 or int(fl["f"]) == f):
			out.append(fl)
	return out


## Ship keys faction f may build in region r (by its Shipyard), [] none.
static func buildable(st: Dictionary, f: int, r: int) -> Array:
	var out: Array = []
	if f < 0 or harbour(r) < 0 or dock(r) < 0:
		return out
	var yard := CState.building(st, r, CData.SHIPYARD)
	var fk := str(CData.FACTIONS[f]["key"])
	for row in CData.ship_rows():
		if (row["factions"] as Array).has(fk) and CData.ship_yard(row, f) <= yard and _cdip().ship_why(st, f, row) == "":
			out.append(str(row["key"]))
	return out


## "" if faction f may order ship `key` in region r now, else why not.
static func ship_check(st: Dictionary, f: int, r: int, key: String) -> String:
	if not on(st):
		return "no ships here"
	if r < 0 or r >= CData.region_count():
		return "bad order"
	var row := CData.ship_row(key)
	if row.is_empty():
		return "no such ship"
	if CState.owner(st, r) != f:
		return "not your region"
	if harbour(r) < 0 or dock(r) < 0:
		return "not a port"
	if not (row["factions"] as Array).has(str(CData.FACTIONS[f]["key"])):
		return "your people do not build these"
	var tw: String = _cdip().ship_why(st, f, row)
	if tw != "":
		return tw
	if CState.building(st, r, CData.SHIPYARD) < CData.ship_yard(row, f):
		return "needs Shipyard %d" % CData.ship_yard(row, f)
	if not CState.siege_at(st, r).is_empty():
		return "besieged"
	if not CState.battle_at(st, r).is_empty():
		return "battle pending there"
	var q: Array = st["regions"][r].get("sq", [])
	if not q.is_empty():
		var lim := int(row.get("launch", 1))
		for k in q:
			lim = mini(lim, int(CData.ship_row(str(k)).get("launch", 1)))
			if str(k) != key:
				lim = 1  # (a batch is of one kind: war canoes behind fire canoes wait a turn)
		if q.size() >= lim:
			return "launching a ship already" if lim == 1 else "the yard launches %d of these a turn" % lim
	if int(row["cost"]) > int(st["factions"][f]["treasury"]):
		return "not enough money"
	return ""


# ----------------------------------------------------------- new campaign ---

## A new campaign of a pack with ships: the starting shipyards and fleets.
static func init(st: Dictionary) -> void:
	st["fleets"] = []
	st["next_fleet"] = 1
	for y in CData.ship_const("START_YARDS", []):
		var r := CData.region_index(str(y[0]))
		if r < 0 or harbour(r) < 0:
			continue
		var rs: Dictionary = st["regions"][r]
		var done := false
		for s in rs["slots"]:
			if int(s[0]) == CData.SHIPYARD:
				s[1] = maxi(int(s[1]), int(y[1]))
				done = true
		if not done:
			(rs["slots"] as Array).append([CData.SHIPYARD, int(y[1])])
	for sf in CData.ship_const("START_FLEETS", []):
		var f := CData.faction_index(str(sf[0]))
		var r := CData.region_index(str(sf[1]))
		if f < 0 or r < 0 or dock(r) < 0 or CState.owner(st, r) != f:
			continue
		var ships: Array = []
		for k in sf[2]:
			if CData.ship_index(str(k)) >= 0:
				ships.append({"t": str(k), "h": 100, "c": 100})
		if not ships.is_empty():
			dock_at(_new_fleet(st, f, dock(r), ships), r)  # (Docking) the start fleets lie in port
	_capt().rise(st, true)  # (N2b) the pirates' start fleets sail under their captains


static func _new_fleet(st: Dictionary, f: int, c: int, ships: Array) -> Dictionary:
	var fl := {"id": int(st["next_fleet"]), "f": f, "x": CGrid.cx(c), "y": CGrid.cy(c), "ships": ships,
		"carry": [], "moved": 0}
	st["next_fleet"] = int(st["next_fleet"]) + 1
	var arr: Array = st["fleets"]
	var i := 0
	while i < arr.size() and int(arr[i]["id"]) < int(fl["id"]):
		i += 1
	arr.insert(i, fl)
	return fl


# ----------------------------------------------------------------- orders ---

## crules.apply_order's fleet orders. Returns "" or why not.
static func apply_order(st: Dictionary, f: int, o: Dictionary) -> String:
	if not on(st):
		return "no ships here"
	for key in ["fleet", "into"]:
		if o.has(key) and fleet(st, int(o[key])).has("flota"):
			return "the flota sails by the Crown's orders"
		if o.has(key) and fleet(st, int(o[key])).has("busy"):
			return "in a sea battle"  # (N3a: pending)
	match str(o.get("t", "")):
		"ship":
			return _order_ship(st, f, int(o.get("r", -1)), str(o.get("ship", "")))
		"embark":
			return _embark(st, f, int(o.get("army", -1)), int(o.get("fleet", -1)))
		"land":
			return _land_order(st, f, int(o.get("fleet", -1)), int(o.get("army", -1)),
				CGrid.at(int(o.get("x", -1)), int(o.get("y", -1))))
		"fmove":
			return move_check(st, f, int(o.get("fleet", -1)), CGrid.at(int(o.get("x", -1)), int(o.get("y", -1))),
				int(o.get("tgt", -1)))
		"fmerge":
			return _fmerge(st, f, int(o.get("fleet", -1)), int(o.get("into", -1)))
		"fcancel":
			var fl := fleet(st, int(o.get("fleet", -1)))
			if fl.is_empty() or int(fl["f"]) != f:
				return "no such fleet"
			_drop_voyage(fl)
			return ""
		"scuttle":
			return _scuttle(st, f, int(o.get("fleet", -1)), int(o.get("ship", -1)))
		"fraid", "fblockade":
			return _csea().station_check(st, f, o)  # (lanes) sail to a lane / a harbour and hold it
		"fdock":
			return _fdock(st, f, o)
		"fundock":
			var uf := fleet(st, int(o.get("fleet", -1)))
			if uf.is_empty() or int(uf["f"]) != f:
				return "no such fleet"
			uf.erase("in")
			uf.erase("dk")
			return ""
		"fshore":
			return _fshore(st, f, o)
	return "unknown order"


## (Docking) fdock {fleet, r}: "" if valid; at the dock already the fleet docks
## at once, else the voyage is a stored one planned with the fleets' moves
## (cturn: a station order, kind 3 of CSea.station_plan).
static func _fdock(st: Dictionary, f: int, o: Dictionary) -> String:
	var sp: Dictionary = _csea().station_plan(st, f, o)
	if sp.has("why"):
		return str(sp["why"])
	var fl := fleet(st, int(o["fleet"]))
	if int(sp["dest"]) == cell(fl):
		_drop_voyage(fl)
		fl.erase("route")
		fl.erase("rgoal")
		dock_at(fl, int(o["r"]))
	return ""


static func _order_ship(st: Dictionary, f: int, r: int, key: String) -> String:
	var why := ship_check(st, f, r, key)
	if why != "":
		return why
	st["factions"][f]["treasury"] = int(st["factions"][f]["treasury"]) - int(CData.ship_row(key)["cost"])
	if not st["regions"][r].has("sq"):
		st["regions"][r]["sq"] = []
	(st["regions"][r]["sq"] as Array).append(key)
	return ""


## "" if army id of faction f may board fleet fid now, else why not.
static func embark_check(st: Dictionary, f: int, id: int, fid: int) -> String:
	var a := CState.army(st, id)
	if a.is_empty() or int(a["f"]) != f:
		return "no such army"
	var fl := fleet(st, fid)
	if fl.is_empty() or int(fl["f"]) != f:
		return "no such fleet"
	if int(a["busy"]) != 0 or _rules().in_battle(st, id):
		return "in a battle"
	if _rules().siege_role(st, a) != 0:
		return "in a siege"
	if not near_fleet(a, fl):
		return "not beside the fleet"
	if carried_units(fl) + CState.unit_count(a) > capacity(fl):
		return "not enough room aboard (%d of %d)" % [carried_units(fl), capacity(fl)]
	return ""


## Army a stands where it can board fleet fl: next to it (Chebyshev 1), or
## in a settlement whose harbour the fleet lies beside.
static func near_fleet(a: Dictionary, fl: Dictionary) -> bool:
	var ac := CState.cell(a)
	var fc := cell(fl)
	if CGrid.cheb(ac, fc) <= 1:
		return true
	var r := CGrid.site_region(ac)
	return r >= 0 and harbour(r) >= 0 and CGrid.cheb(harbour(r), fc) <= 1


## The land cells an army may stand on to board fleet fl, ascending: the
## passable cells beside it (Chebyshev 1) and the site of every region whose
## harbour lies beside it. Agrees with near_fleet.
static func boarding_cells(_st: Dictionary, fl: Dictionary) -> PackedInt32Array:
	var fc := cell(fl)
	var seen := {}
	for c in _ring1(fc):
		if CGrid.passable(c):
			seen[c] = 1
	for r in CData.region_count():
		var h := harbour(r)
		if h >= 0 and CGrid.cheb(h, fc) <= 1 and CGrid.site(r) >= 0:
			seen[CGrid.site(r)] = 1
	var out := PackedInt32Array()
	for c in seen.keys():
		out.append(int(c))
	out.sort()
	return out


## The open-sea cells a fleet may lie on to take army a aboard, ascending:
## beside the army, and beside the harbour of the region whose site it holds.
## Agrees with near_fleet.
static func pickup_cells(_st: Dictionary, a: Dictionary) -> PackedInt32Array:
	var ac := CState.cell(a)
	var seen := {}
	for c in _ring1(ac):
		if is_sea(c):
			seen[c] = 1
	var r := CGrid.site_region(ac)
	if r >= 0 and harbour(r) >= 0:
		for c in _ring1(harbour(r)):
			if is_sea(c):
				seen[c] = 1
	var out := PackedInt32Array()
	for c in seen.keys():
		out.append(int(c))
	out.sort()
	return out


## Cell c and its eight neighbours that are on the grid.
static func _ring1(c: int) -> Array:
	var out: Array = [c]
	for k in 8:
		var j := CGrid.at(CGrid.cx(c) + CGrid.DX[k], CGrid.cy(c) + CGrid.DY[k])
		if j >= 0:
			out.append(j)
	return out


## A move order's "fleet" (board on arriving): "" if army a of faction f may
## march to board it, else why not.
static func board_order_check(st: Dictionary, f: int, a: Dictionary, fid: int) -> String:
	var fl := fleet(st, fid)
	if fl.is_empty() or int(fl["f"]) != f:
		return "no such fleet"
	if int(a["busy"]) != 0 or _rules().in_battle(st, int(a["id"])):
		return "in a battle"
	if _rules().siege_role(st, a) != 0:
		return "in a siege"
	if CState.unit_count(a) > capacity(fl):
		return "not enough room aboard (%d of %d)" % [CState.unit_count(a), capacity(fl)]
	return ""


## After the players' moves: armies marching to board a fleet (dest_fleet) that
## stand beside it go aboard; one whose march ended without it (or whose fleet
## is gone) forgets the plan (event board_missed); the rest march on.
static func board_on_arrival(st: Dictionary) -> void:
	if not on(st):
		return
	var ids: Array = []
	for a in st["armies"]:
		if int(a.get("dest_fleet", -1)) >= 0:
			ids.append(int(a["id"]))
	for id in ids:
		var a := CState.army(st, id)
		if a.is_empty():
			continue
		var fid := int(a["dest_fleet"])
		if embark_check(st, int(a["f"]), id, fid) == "":
			_embark(st, int(a["f"]), id, fid)
		elif int(a.get("dest_x", -1)) < 0 or fleet(st, fid).is_empty():
			a.erase("dest_fleet")
			if int(a.get("dest_x", -1)) >= 0:
				_rules()._drop_march(a)
			_rules().event(st, {"k": "board_missed", "f": int(a["f"]), "army": id, "fleet": fid})


static func _embark(st: Dictionary, f: int, id: int, fid: int) -> String:
	var why := embark_check(st, f, id, fid)
	if why != "":
		return why
	var fl := fleet(st, fid)
	var i := CState.army_index(st, id)
	var a: Dictionary = st["armies"][i]
	(st["armies"] as Array).remove_at(i)
	_rules()._drop_march(a)
	a["stance"] = CData.ST_DEFAULT
	(fl["carry"] as Array).append(a)
	_rules().event(st, {"k": "embarked", "f": f, "army": id, "fleet": fid, "r": int(a["r"])})
	return ""


## Land cell c is somewhere faction f may land: passable, a land it may
## enter, not a hostile settlement, no enemy army on it.
static func land_ok(st: Dictionary, f: int, c: int) -> bool:
	if c < 0 or not CGrid.passable(c):
		return false
	var r := CGrid.region(c)
	if _rules().can_enter(st, f, r) != "":
		return false
	var sr := CGrid.site_region(c)
	if sr >= 0 and not CState.friendly(st, f, CState.owner(st, sr)):
		return false
	for e in st["armies"]:
		if CState.cell(e) == c and not CState.friendly(st, f, int(e["f"])):
			return false
	return true


## Where fleet fl (at its cell) lands troops aiming for cell want: want if
## it is beside the fleet and fit, else the fit land cell beside the fleet
## nearest it (ties by cell index), -1 none.
static func landing_cell(st: Dictionary, f: int, fl: Dictionary, want: int) -> int:
	var fc := cell(fl)
	if want >= 0 and docked(fl) >= 0 and want == CGrid.site(docked(fl)) and land_ok(st, f, want):
		return want  # (Docking) into the city from the quay
	if want >= 0 and CGrid.cheb(want, fc) <= 1 and land_ok(st, f, want):
		return want
	var best := -1
	var bd := INF
	for k in 8:
		var j := CGrid.at(CGrid.cx(fc) + CGrid.DX[k], CGrid.cy(fc) + CGrid.DY[k])
		if j < 0 or not land_ok(st, f, j):
			continue
		var d := CGrid.d2(j, want) if want >= 0 else 0
		if d < bd or (d == bd and j < best):
			bd = d
			best = j
	return best


static func _land_order(st: Dictionary, f: int, fid: int, id: int, c: int) -> String:
	var fl := fleet(st, fid)
	if fl.is_empty() or int(fl["f"]) != f:
		return "no such fleet"
	if (fl["carry"] as Array).is_empty():
		return "nobody aboard"
	var dr := docked(fl)
	var into_city := dr >= 0 and c >= 0 and c == CGrid.site(dr)  # (Docking) straight into the settlement
	if c < 0 or (CGrid.cheb(c, cell(fl)) > 1 and not into_city):
		return "not beside the fleet"
	if not land_ok(st, f, c):
		return "cannot land there"
	if id >= 0 and carrier(st, id) != fl:
		return "not aboard"
	if dr >= 0 and not into_city:
		fl.erase("in")  # (Docking) a landing anywhere but the city casts off
		fl.erase("dk")
	var dfn := landing_defenders(st, fl, c)
	if not dfn.is_empty() and not _contest(st, fl, dfn, c, id):
		return ""  # (2026-11-02) the fleets in the port came out: the landing waits on the sea battle, or was beaten off
	land(st, fl, c, id)
	return ""


## Land the troops of fleet fl (army id, or all with -1) on cell c (fit:
## land_ok). Their move ends for this turn. (2026-11-02) The event "landed"
## names the region's owner ("to"), the units, the fleet's ships and its
## captain; the fleet is seen by that owner this turn and the next while it
## lies where it landed them ("lw" [turn, owner, its cell]: campaign/csight.gd).
static func land(st: Dictionary, fl: Dictionary, c: int, id: int = -1) -> void:
	var keep: Array = []
	var lr := CGrid.region(c)
	var lo := CState.owner(st, lr) if lr >= 0 else -1
	var keys: Array = []
	for sh in fl["ships"]:
		keys.append(str(sh["t"]))
	var cap: Dictionary = _capt().of_fleet(st, int(fl["id"]))
	if lo >= 0 and lo != int(fl["f"]) and not CState.friendly(st, lo, int(fl["f"])):
		fl["lw"] = [int(st["turn"]), lo, cell(fl)]
		if shore_on() and not CState.is_human(st, int(fl["f"])) and CState.at_war(st, int(fl["f"]), lo) \
				and shore_region(fl) == lr and _ai_fleet().supports_shore(st, int(fl["f"]), true):
			set_shore(st, fl, lr, int(st["turn"]))  # (2026-11-05: the transports stay off the beach for the battle)
	for a in fl["carry"]:
		if id >= 0 and int(a["id"]) != id:
			keep.append(a)
			continue
		CState.place(a, c)
		a["moved"] = 1
		a["mp"] = 0
		a["busy"] = 0
		a["idle"] = 0
		_rules()._drop_march(a)
		a["stance"] = CData.ST_DEFAULT
		_rules()._insert_army(st, a)
		a["mp"] = 0
		var lev := {"k": "landed", "f": int(a["f"]), "army": int(a["id"]), "fleet": int(fl["id"]),
			"r": lr, "x": CGrid.cx(c), "y": CGrid.cy(c), "n": CState.unit_count(a), "ships": keys}
		if lo >= 0 and lo != int(a["f"]):
			lev["to"] = lo
		if not cap.is_empty():
			lev["cap"] = str(cap.get("nm", ""))
		_rules().event(st, lev)
	fl["carry"] = keep


## (2026-11-02) The fleets that defend a landing of fleet fl on land cell lc:
## those at war with fl's faction lying docked in the port of lc's region
## that reach fl's cell this turn (straight line at their pace), not in a
## pending battle, not the flota nor a story fleet, not spared by the
## tutorial's shield; in id order.
static func landing_defenders(st: Dictionary, fl: Dictionary, lc: int) -> Array:
	var out: Array = []
	var r := CGrid.region(lc)
	if r < 0:
		return out
	var f := int(fl["f"])
	for e in fleets(st):
		if docked(e) != r or (e["ships"] as Array).is_empty() or e.has("busy") or e.has("sto") or e.has("flota"):
			continue
		if not CState.at_war(st, f, int(e["f"])) or spared(st, f, int(e["f"])):
			continue
		if CGrid.octile(cell(e), cell(fl)) > maxi(speed(e), 1):
			continue
		out.append(e)
	return out


## (2026-11-02) The fleets docked in the port (dfn, landing_defenders) meet
## fleet fl's landing on cell lc (army id, or all with -1): an AI defender
## stays behind the mole when CAIFleet.fights_landing says so (the landing
## goes on); else they cast off and fight it at fl's cell with fl and the
## friendly fleets in its zone (a pending battle with a human in it: the
## landing waits on it, the battle's "land" [fleet, cell, army]; otherwise
## resolved now). Event "landing_contested" (how: withdrew / pending / won /
## lost). True: land now.
static func _contest(st: Dictionary, fl: Dictionary, dfn: Array, lc: int, id: int = -1) -> bool:
	var f := int(fl["f"])
	var c := cell(fl)
	var g := int(dfn[0]["f"])
	var att: Array = [fl]
	for e in fleets(st):
		if e != fl and CState.friendly(st, f, int(e["f"])) and docked(e) < 0 and not e.has("busy") \
				and not (e["ships"] as Array).is_empty() and CGrid.within_m(c, cell(e), FLEET_ZONE):
			att.append(e)
	var ev := {"k": "landing_contested", "f": f, "to": g, "r": CGrid.region(lc), "fleet": int(fl["id"]),
		"x": CGrid.cx(c), "y": CGrid.cy(c)}
	if not _with_human(st, dfn) and not _ai_fleet().fights_landing(st, g, _side_power(st, dfn, true), _side_power(st, att, false)):
		ev["how"] = "withdrew"
		if shore_on() and CGrid.region(lc) >= 0 and _ai_fleet().supports_shore(st, g, false):
			for e in dfn:
				set_shore(st, e, CGrid.region(lc), int(st["turn"]))  # (2026-11-05: behind the mole, its guns and crews for the shore)
			ev["how"] = "support"
		_rules().event(st, ev)
		return true
	var docks: Array = []  # (2026-11-05) [fleet id, the port it lay in], for a stand-off (apply_sea)
	for e in dfn:
		docks.append([int(e["id"]), docked(e)])
		e.erase("in")  # (they cast off to meet the landing)
		e.erase("dk")
	for e in att + dfn:
		_drop_voyage(e)
		e.erase("route")
		e.erase("rgoal")
		e["moved"] = 1
	if _with_human(st, att + dfn):
		_pending(st, att, dfn, c)
		var b: Dictionary = st["battles"].back()
		b["land"] = [int(fl["id"]), lc, id]
		b["dock"] = docks
		ev["how"] = "pending"
		ev["battle"] = int(b["id"])
		_rules().event(st, ev)
		return false
	resolve(st, att, dfn, c)
	ev["how"] = "won" if _att_won else "lost"
	_rules().event(st, ev)
	return _att_won and not fleet(st, int(fl["id"])).is_empty() and not (fl["carry"] as Array).is_empty()


## (2026-11-02) After a contested landing's pending sea battle (b["land"]
## [fleet, cell, army, the voyage's last cell (a battle met on the way in;
## optional)]): a won battle puts the troops ashore now beside the fleet
## (landing_cell; met on the way in, the fleet first sails on to the voyage's
## last cell); they may march next turn (the landing's turn is over).
static func _land_after(st: Dictionary, b: Dictionary, won: bool, how: String = "") -> void:
	var ld: Array = b["land"]
	var fl := fleet(st, int(ld[0]))
	if fl.is_empty() or fl.has("busy") or (fl["carry"] as Array).is_empty():
		return
	var f := int(fl["f"])
	if won and ld.size() > 3 and int(ld[3]) >= 0 and is_sea(int(ld[3])):
		place(fl, int(ld[3]))
	var c := cell(fl)
	var lc := landing_cell(st, f, fl, int(ld[1]))
	var ev := {"k": "landing_contested", "f": f, "r": CGrid.region(int(ld[1])), "fleet": int(fl["id"]), "x": CGrid.cx(c), "y": CGrid.cy(c),
		"how": how if how != "" else ("won" if won else "lost")}
	if int(b.get("def_f", -1)) >= 0:
		ev["to"] = int(b["def_f"])
	_rules().event(st, ev)
	if not won:
		return
	if lc < 0:
		_rules().event(st, {"k": "fmove_failed", "f": f, "fleet": int(fl["id"]), "why": "nowhere to land"})
		return
	var id := int(ld[2]) if ld.size() > 2 else -1
	var ids: Array = []
	for a in fl["carry"]:
		if id < 0 or int(a["id"]) == id:
			ids.append(int(a["id"]))
	land(st, fl, lc, id)
	if fl.has("lw"):
		fl["lw"][0] = int(st["turn"]) - 1  # (the landing belongs to the turn just resolved)
	for aid in ids:
		var a := CState.army(st, int(aid))
		if a.is_empty():
			continue
		a["moved"] = 0
		a["mp"] = CState.full_mp(st, a)


static func _fmerge(st: Dictionary, f: int, fid: int, into: int) -> String:
	var a := fleet(st, fid)
	var b := fleet(st, into)
	if a.is_empty() or b.is_empty() or int(a["f"]) != f or int(b["f"]) != f or fid == into:
		return "no such fleet"
	if CGrid.cheb(cell(a), cell(b)) > 1:
		return "too far apart"
	if docked(a) >= 0 and docked(b) < 0 and cell(a) == cell(b):
		b["in"] = a["in"]  # (Docking) the merged fleet lies docked where the one that was did
	(b["ships"] as Array).append_array(a["ships"])
	(b["carry"] as Array).append_array(a["carry"])
	b["moved"] = maxi(int(a["moved"]), int(b["moved"]))
	_capt().merged(st, fid, into)  # (N2b) the more famous captain commands
	(st["fleets"] as Array).erase(a)
	return ""


static func _scuttle(st: Dictionary, f: int, fid: int, k: int) -> String:
	var fl := fleet(st, fid)
	if fl.is_empty() or int(fl["f"]) != f:
		return "no such fleet"
	var ships: Array = fl["ships"]
	if k < 0 or k >= ships.size():
		return "bad order"
	if ships.size() == 1 and not (fl["carry"] as Array).is_empty():
		return "troops aboard"
	ships.remove_at(k)
	_sink_extra(st, fl, [])
	if ships.is_empty():
		(st["fleets"] as Array).erase(fl)
	return ""


# --------------------------------------------------------------- voyages ---

## Cells fleet fl of faction f may not enter: the zones of enemy fleets at
## war (but the target's: tgt), and for a coastal fleet the open water.
## land_at (a landing's land cell, -1 none): the zones of the fleets lying
## within FLEET_ZONE + 1 of it are left open (the contested landing's way in).
static func block_mask(st: Dictionary, f: int, tgt: int = -1, land_at: int = -1) -> PackedByteArray:
	ensure()
	var m := PackedByteArray()
	m.resize(CGrid.count())
	m.fill(0)
	for e in fleets(st):
		if int(e["id"]) == tgt or not CState.at_war(st, f, int(e["f"])) or docked(e) >= 0 or spared(st, f, int(e["f"])):
			continue
		if land_at >= 0 and CGrid.cheb(cell(e), land_at) <= CGrid.m(FLEET_ZONE + 1):
			continue
		for c in CGrid.disc_m(cell(e), FLEET_ZONE):
			m[c] = 1
	return m


## A path of fleet fl from where it is to goal (adjacent: stop beside it, a
## landing or an enemy fleet) with the fleet's points: {path, t, m} as
## CGrid.find_path, or {} none.
static func find_path(fl: Dictionary, goal: int, block: PackedByteArray, adjacent: bool,
		max_turns: int = MAX_TURNS, max_nodes: int = -1) -> Dictionary:
	ensure()
	if max_nodes < 0:
		max_nodes = CGrid.m2(MAX_NODES)  # (MAX_NODES: an area of old cells)
	var start := cell(fl)
	var full := speed(fl)
	if start < 0 or goal < 0 or full <= 0:
		return {}
	if (adjacent and CGrid.cheb(start, goal) <= 1) or (not adjacent and start == goal):
		return {"path": [], "t": [], "m": []}
	var wind := sails(fl)
	var coast := coastal(fl)
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))
	var n := CGrid.count()
	var w := CGrid.width()
	var has_block := block.size() == n
	# No free water at the goal (an enemy's zone, the open sea for canoes):
	# no way, without flooding the sea to find out.
	var open := false
	for dy in range(-1, 2) if adjacent else [0]:
		for dx in range(-1, 2) if adjacent else [0]:
			var j := CGrid.at(goal % w + dx, goal / w + dy)
			if j >= 0 and _sea[j] != 0 and not (has_block and block[j] != 0) and not (coast and _cd[j] > lim):
				open = true
	if not open:
		return {}
	var g := PackedInt32Array()
	g.resize(n)
	g.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var hh := PackedInt32Array()  # the estimate per cell, set when first reached
	hh.resize(n)
	var gx := goal % w
	var gy := goal / w
	var m0 := full if int(fl.get("moved", 0)) == 0 else 0
	g[start] = full - m0
	var cs := _hcost(wind)  # step costs by direction (the estimate's too)
	var dxs := PackedInt32Array(CGrid.DX)
	var dys := PackedInt32Array(CGrid.DY)
	# Open cells in buckets by estimated total (integers, small): pushing and
	# taking the cheapest are a few steps, not a heap's (LIFO in a bucket).
	var bk: Array = []
	var cur := g[start] + _hs(start, gx, gy, w, cs)
	hh[start] = cur - g[start]
	bk.resize(cur + 1)
	bk[cur] = [start]
	var found := -1
	var nodes := 0
	var cap := max_turns * full + full
	while true:
		while cur < bk.size() and (bk[cur] == null or (bk[cur] as Array).is_empty()):
			cur += 1
		if cur >= bk.size():
			break
		var u: int = (bk[cur] as Array).pop_back()
		var gu := g[u]
		if cur != gu + hh[u]:
			continue
		var ux := u % w
		var uy := u / w
		if adjacent:
			if absi(ux - gx) <= 1 and absi(uy - gy) <= 1:
				found = u
				break
		elif u == goal:
			found = u
			break
		nodes += 1
		if nodes > max_nodes or gu > cap:
			break
		var t := gu / full
		var left := full - (gu - t * full)
		if gu > 0 and gu % full == 0:
			t = gu / full - 1
			left = 0
		for k in 8:
			var v := _snb[u * 8 + k]
			if v < 0 or (has_block and block[v] != 0) or (coast and _cd[v] > lim):
				continue
			var c := cs[k]
			var ng := gu + c if left >= c else (t + 1) * full + c
			var gv := g[v]
			if ng < gv:
				if gv == INF:
					# The estimate (as _hs, inline): the diagonal part on the
					# goal's diagonal, the rest on its axis.
					var dx := gx - ux - dxs[k]
					var dy := gy - uy - dys[k]
					var ax := absi(dx)
					var ay := absi(dy)
					var dg := mini(ax, ay)
					var dd := (1 if dy < 0 else 3) if dx >= 0 else (7 if dy < 0 else 5)
					var sd := (2 if dx > 0 else 6) if ax >= ay else (4 if dy > 0 else 0)
					hh[v] = (dg * cs[dd] + (maxi(ax, ay) - dg) * cs[sd]) * 5 / 4
				g[v] = ng
				prev[v] = u
				var fv := ng + hh[v]
				if fv >= bk.size():
					bk.resize(fv + 64)
				if bk[fv] == null:
					bk[fv] = [v]
				else:
					(bk[fv] as Array).append(v)
				if fv < cur:
					cur = fv
	if found < 0:
		return {}
	var path: Array = []
	var c2 := found
	while c2 != start:
		path.push_front(c2)
		c2 = prev[c2]
	var ts: Array = []
	var ms: Array = []
	for c3 in path:
		var gv := g[c3]
		var tt := gv / full
		var lf := full - (gv - tt * full)
		if gv > 0 and gv % full == 0:
			tt -= 1
			lf = 0
		ts.append(tt)
		ms.append(lf)
	return {"path": path, "t": ts, "m": ms}


## The search's estimate from cell c to the goal (gx, gy): the cheapest
## straight-line way in free water with the step costs `cs` (by direction),
## the diagonal part on the goal's diagonal and the rest on its axis.
static func _hs(c: int, gx: int, gy: int, w: int, cs: PackedInt32Array) -> int:
	var dx := gx - c % w
	var dy := gy - c / w
	var ax := absi(dx)
	var ay := absi(dy)
	var dg := mini(ax, ay)
	var d := (1 if dy < 0 else 3) if dx >= 0 else (7 if dy < 0 else 5)
	var s := (2 if dx > 0 else 6) if ax >= ay else (4 if dy > 0 else 0)
	return (dg * cs[d] + (maxi(ax, ay) - dg) * cs[s]) * 5 / 4


## Step costs by direction for the search's estimate (with the wind or rowed).
static func _hcost(wind: bool) -> PackedInt32Array:
	var cs := PackedInt32Array()
	for k in 8:
		cs.append(_cost_w[k] if wind else (10 if k % 2 == 0 else 14))
	return cs


## Sea cells fleet fl reaches: per cell the turn (0 this turn ... max_t), -1
## never (Dijkstra on the find_path costs; the view's reach preview).
static func reach(st: Dictionary, fl: Dictionary, max_t: int = 0) -> PackedInt32Array:
	ensure()
	var n := CGrid.count()
	var out := PackedInt32Array()
	out.resize(n)
	out.fill(-1)
	var full := speed(fl)
	if full <= 0 or int(fl.get("moved", 0)) != 0:
		return out
	var block := block_mask(st, int(fl["f"]))
	var wind := sails(fl)
	var coast := coastal(fl)
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))
	var g := PackedInt32Array()
	g.resize(n)
	g.fill(INF)
	var start := cell(fl)
	g[start] = 0
	var heap: Array[int] = [start]
	var cap := (max_t + 1) * full
	while not heap.is_empty():
		var top: int = CGrid._pop(heap)
		var u := top & CGrid.PACK_MASK
		var gu := g[u]
		if top >> CGrid.PACK_BITS != gu:
			continue
		var t := gu / full
		var left := full - (gu - t * full)
		if gu > 0 and gu % full == 0:
			t -= 1
			left = 0
		out[u] = t
		for k in 8:
			var v := _snb[u * 8 + k]
			if v < 0 or block[v] != 0 or (coast and _cd[v] > lim):
				continue
			var c := _cost_w[k] if wind else (10 if k % 2 == 0 else 14)
			var ng := gu + c if left >= c else (t + 1) * full + c
			if ng <= cap and ng < g[v]:
				g[v] = ng
				CGrid._push(heap, ng * CGrid.PACK + v)
	return out


## The enemy fleet (at war with f) whose zone holds cell c, nearest first
## (-1 none).
static func zone_owner(st: Dictionary, f: int, c: int) -> int:
	var best := -1
	var bd := INF
	for e in fleets(st):
		if not CState.at_war(st, f, int(e["f"])) or docked(e) >= 0 or spared(st, f, int(e["f"])):
			continue
		if CGrid.within_m(cell(e), c, FLEET_ZONE) and CGrid.d2(cell(e), c) < bd:
			bd = CGrid.d2(cell(e), c)
			best = int(e["id"])
	return best


## Plan of a voyage of fleet fid of faction f to cell dest (a sea cell, or a
## coast cell to land on) or after enemy fleet tgt: {path, t, m, goal, land,
## tgt} or {why}. A destination in an enemy fleet's zone is an attack on it.
static func plan(st: Dictionary, f: int, fid: int, dest: int, tgt: int = -1, max_turns: int = MAX_TURNS) -> Dictionary:
	ensure()
	var fl := fleet(st, fid)
	if fl.is_empty() or int(fl["f"]) != f:
		return {"why": "no such fleet"}
	if int(fl.get("moved", 0)) != 0:
		return {"why": "already sailed this turn"}
	if fl["ships"].is_empty():
		return {"why": "no ships"}
	var landing := false
	var join := -1
	if tgt >= 0:
		var tf := fleet(st, tgt)
		if tf.is_empty():
			return {"why": "no such fleet"}
		if int(tf["f"]) != f and not CState.at_war(st, f, int(tf["f"])):
			return {"why": "not our fleet"}
		if int(tf["f"]) != f and docked(tf) >= 0:
			return {"why": "docked in port"}  # (Docking) behind the mole: nothing to fight
		if int(tf["f"]) == f:
			if tgt == fid:
				return {"why": "a fleet cannot join itself"}
			if tf.has("flota"):
				return {"why": "the flota sails by the Crown's orders"}
			if tf.has("busy"):
				return {"why": "in a sea battle"}
			join = tgt
			tgt = -1
		dest = cell(tf)
	elif dest < 0:
		return {"why": "bad order"}
	elif not is_sea(dest):
		if not CGrid.passable(dest):
			return {"why": "not on the sea"}
		landing = true
	else:
		var zo := zone_owner(st, f, dest)
		if zo >= 0:
			tgt = zo
			dest = cell(fleet(st, zo))
	if landing:
		if (fl["carry"] as Array).is_empty():
			return {"why": "nobody aboard to land"}
		if _sea_next(dest) < 0:
			return {"why": "not on the coast"}
		var r := CGrid.region(dest)
		if _rules().can_enter(st, f, r) != "":
			return {"why": _rules().can_enter(st, f, r)}
	if coastal(fl) and not coastal_link(cell(fl), dest):
		return {"why": "too far from the coast for canoes"}
	var block := block_mask(st, f, tgt)
	var p := _cached_route(fl, dest, block, max_turns) if (tgt < 0 and join < 0) else {}
	if p.is_empty():
		p = find_path(fl, dest, block, landing or tgt >= 0 or join >= 0, max_turns)
	var contest := 0
	if p.is_empty() and landing:
		# (2026-11-02) every way to the beach lies in the zone of a fleet guarding it: the landing is contested
		# (a sea battle when the voyage enters that zone), not refused.
		p = find_path(fl, dest, block_mask(st, f, tgt, dest), true, max_turns)
		contest = 1
	if p.is_empty():
		return {"why": "no way there by sea"}
	p["goal"] = dest
	p["land"] = 1 if landing else 0
	p["contest"] = contest
	p["tgt"] = tgt
	p["join"] = join
	return p


## The rest of the route fleet fl was found last turn to `goal` (state
## "route", "rgoal": the cells not yet sailed), as find_path returns it,
## when it still starts beside the fleet, keeps clear of `block` (and the
## open sea for canoes) and ends within max_turns; else {} (search again).
## A route the search found stays the cheapest while nothing blocks it, so
## a long voyage is searched once, not every turn.
static func _cached_route(fl: Dictionary, goal: int, block: PackedByteArray, max_turns: int) -> Dictionary:
	if not fl.has("route") or int(fl.get("rgoal", -1)) != goal:
		return {}
	var route: Array = fl["route"]
	var full := speed(fl)
	if route.is_empty() or full <= 0:
		return {}
	var wind := sails(fl)
	var coast := coastal(fl)
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))
	var has_block := block.size() == CGrid.count()
	var u := cell(fl)
	var gu := 0
	var ts: Array = []
	var ms: Array = []
	for c in route:
		var v := int(c)
		var k := -1
		for d in 8:
			if _snb[u * 8 + d] == v:
				k = d
				break
		if k < 0 or (has_block and block[v] != 0) or (coast and _cd[v] > lim):
			return {}
		var t := gu / full
		var left := full - (gu - t * full)
		if gu > 0 and gu % full == 0:
			t = gu / full - 1
			left = 0
		var cost := _cost_w[k] if wind else (10 if k % 2 == 0 else 14)
		gu = gu + cost if left >= cost else (t + 1) * full + cost
		var tt := gu / full
		var lf := full - (gu - tt * full)
		if gu > 0 and gu % full == 0:
			tt -= 1
			lf = 0
		if tt > max_turns:
			return {}
		ts.append(tt)
		ms.append(lf)
		u = v
	return {"path": route.duplicate(), "t": ts, "m": ms}


static func move_check(st: Dictionary, f: int, fid: int, dest: int, tgt: int = -1) -> String:
	var p := plan(st, f, fid, dest, tgt)
	return str(p.get("why", ""))


static func _drop_voyage(fl: Dictionary) -> void:
	fl.erase("dest_x")
	fl.erase("dest_y")
	fl.erase("tgt")
	fl.erase("land")
	fl.erase("join")
	fl.erase("dk")


## Fleet fl's stored voyage as [cell, tgt] ([-1, -1] none); tgt is the enemy
## fleet it chases, or the fleet of its own faction it sails to join.
static func voyage(fl: Dictionary) -> Array:
	var c := CGrid.at(int(fl.get("dest_x", -1)), int(fl.get("dest_y", -1))) if fl.has("dest_x") else -1
	return [c, int(fl.get("tgt", fl.get("join", -1)))]


## Run a phase's voyages: moves [[fleet id, dest cell, faction, persist,
## tgt, dk], ...] (dk: the region whose dock the voyage ends at, docking there
## on arriving; optional, -1). Paths are planned first, then every fleet takes one step a
## round (by id); a step into an enemy fleet's zone is a sea battle at once
## (every fleet in it stops). A voyage that ends on a coast cell lands the
## troops. persist: a voyage not finished this turn is stored and goes on.
static func execute_moves(st: Dictionary, moves: Array) -> void:
	if not on(st) or moves.is_empty():
		return
	ensure()
	var list := moves.duplicate()
	list.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	var plans: Array = []
	var seen := {}
	for m in list:
		var fid := int(m[0])
		if seen.has(fid):
			continue
		seen[fid] = 1
		var fl := fleet(st, fid)
		if fl.is_empty() or int(fl["f"]) != int(m[2]):
			continue
		var p := plan(st, int(m[2]), fid, int(m[1]), int(m[4]) if m.size() > 4 else -1)
		if p.has("why"):
			_drop_voyage(fl)
			_rules().event(st, {"k": "fmove_failed", "f": int(m[2]), "fleet": fid, "why": str(p["why"])})
			continue
		fl.erase("in")  # (Docking) any planned voyage casts off, even for zero steps
		var dk := int(m[5]) if m.size() > 5 else -1
		var steps: Array = []
		var path: Array = p["path"]
		for i in path.size():
			if int(p["t"][i]) == 0:
				steps.append(int(path[i]))
		var done := steps.size() == path.size()
		fl.erase("route")
		fl.erase("rgoal")
		if not done and int(p["tgt"]) < 0 and int(p["join"]) < 0:
			fl["route"] = path.slice(steps.size())
			fl["rgoal"] = int(p["goal"])
		if int(p["join"]) >= 0:
			# A join is kept until the merge below (or it fails): the target
			# moves, so the destination is its cell as planned this turn.
			_drop_voyage(fl)
			fl["join"] = int(p["join"])
			fl["dest_x"] = CGrid.cx(int(p["goal"]))
			fl["dest_y"] = CGrid.cy(int(p["goal"]))
		elif done or int(m[3]) == 0:
			_drop_voyage(fl)
		else:
			var dc := int(m[1]) if int(p["tgt"]) < 0 else int(p["goal"])
			fl["dest_x"] = CGrid.cx(dc)
			fl["dest_y"] = CGrid.cy(dc)
			if int(p["tgt"]) >= 0:
				fl["tgt"] = int(p["tgt"])
			if int(p["land"]) != 0:
				fl["land"] = 1
			fl.erase("dk")
			if dk >= 0:
				fl["dk"] = dk
		fl["moved"] = 1
		plans.append({"id": fid, "steps": steps, "done": done, "goal": int(p["goal"]), "land": int(p["land"]),
			"stop": false, "dk": dk, "tgt": int(p["tgt"]), "contest": int(p.get("contest", 0)), "after": false})
	_mlog = []
	var rounds := 0
	for p in plans:
		rounds = maxi(rounds, (p["steps"] as Array).size())
		# The fleets at war with it (the wars do not change while they sail; the tutorial's
		# shield spares a human's and an AI's fleets but for the voyage's own target).
		var pf := int(fleet(st, int(p["id"]))["f"])
		var foes0: Array = []
		for e in fleets(st):
			if CState.at_war(st, pf, int(e["f"])) and not e.has("busy") and docked(e) < 0 \
					and (int(e["id"]) == int(p["tgt"]) or not spared(st, pf, int(e["f"]))):
				foes0.append(e)
		p["foes"] = foes0
	for i in rounds:
		for p in plans:
			if bool(p["stop"]) or i >= (p["steps"] as Array).size():
				continue
			var fl := fleet(st, int(p["id"]))
			if fl.is_empty():
				p["stop"] = true
				continue
			var c := int(p["steps"][i])
			place(fl, c)
			_mlog.append([int(fl["id"]), c])
			sink_afloat(st, int(fl["f"]), c)
			var foes: Array = []
			for e in p["foes"]:
				if not (e["ships"] as Array).is_empty() and not e.has("busy") and CGrid.within_m(c, cell(e), FLEET_ZONE):
					foes.append(e)
			if foes.is_empty():
				continue
			var nb := (st["battles"] as Array).size()
			var ns := int(st["stats"].get("sea_battles", 0))
			var involved := sea_battle(st, fl, foes, c)
			for q in plans:
				if involved.has(int(q["id"])):
					q["stop"] = true
			p["stop"] = true
			if int(p["contest"]) != 0 and int(p["land"]) != 0 and bool(p["done"]) and not (fl["carry"] as Array).is_empty():
				# (2026-11-02) the contested landing's sea battle: it lands if it wins (now, or once the battle is resolved)
				var lr := CGrid.region(int(p["goal"]))
				var cev := {"k": "landing_contested", "f": int(fl["f"]), "to": int(foes[0]["f"]), "r": lr, "fleet": int(fl["id"]),
					"x": CGrid.cx(c), "y": CGrid.cy(c)}
				if fl.has("busy") and (st["battles"] as Array).size() > nb:
					var nbat: Dictionary = st["battles"].back()
					nbat["land"] = [int(fl["id"]), int(p["goal"]), -1, int(p["steps"].back())]  # (the beach-side cell it sails on to)
					cev["how"] = "pending"
					cev["battle"] = int(nbat["id"])
					_rules().event(st, cev)
				elif int(st["stats"].get("sea_battles", 0)) > ns:
					cev["how"] = "won" if _att_won else "lost"
					_rules().event(st, cev)
					if _att_won and not fleet(st, int(fl["id"])).is_empty():
						p["after"] = true
	for p in plans:
		if (bool(p["stop"]) and not bool(p["after"])) or not bool(p["done"]) or int(p["land"]) == 0:
			continue
		var fl := fleet(st, int(p["id"]))
		if fl.is_empty() or (fl["carry"] as Array).is_empty() or fl.has("busy"):
			continue
		if bool(p["after"]) and not (p["steps"] as Array).is_empty():
			place(fl, int(p["steps"].back()))  # (a contested landing won at sea: on to the beach)
		var lc := landing_cell(st, int(fl["f"]), fl, int(p["goal"]))
		if lc < 0:
			_rules().event(st, {"k": "fmove_failed", "f": int(fl["f"]), "fleet": int(fl["id"]), "why": "nowhere to land"})
			continue
		var dfn := landing_defenders(st, fl, lc)
		if not dfn.is_empty() and not _contest(st, fl, dfn, lc):
			continue
		land(st, fl, lc)
	# (Docking) a voyage that ended at its dock docks the fleet (the port still ours / friendly's).
	for p in plans:
		var dkr := int(p["dk"])
		if dkr < 0 or bool(p["stop"]) or not bool(p["done"]):
			continue
		var dfl := fleet(st, int(p["id"]))
		if dfl.is_empty() or dfl.has("busy") or cell(dfl) != dock(dkr) or not can_dock(st, int(dfl["f"]), dkr):
			continue
		_drop_voyage(dfl)
		dock_at(dfl, dkr)
	_join_pass(st)
	if not _mlog.is_empty():
		_rules().event(st, {"k": "fmoves", "steps": _mlog.duplicate()})


## After the fleets have sailed: in fleet-id order every fleet with a stored
## join merges into its target when within a cell of it (the target's id
## survives; other joins to the merged fleet follow it); a target that is
## gone (or not ours any more, or a flota) drops the join.
static func _join_pass(st: Dictionary) -> void:
	var ids: Array = []
	for fl in fleets(st):
		if fl.has("join"):
			ids.append(int(fl["id"]))
	for id in ids:
		var fl := fleet(st, id)
		if fl.is_empty() or not fl.has("join") or fl.has("busy"):
			continue
		var tid := int(fl["join"])
		var tf := fleet(st, tid)
		if tf.is_empty() or int(tf["f"]) != int(fl["f"]) or tf.has("flota") or tid == id:
			_drop_voyage(fl)
			continue
		if tf.has("busy") or CGrid.cheb(cell(fl), cell(tf)) > 1:
			continue
		if _fmerge(st, int(fl["f"]), id, tid) == "":
			_rules().event(st, {"k": "fleets_joined", "f": int(tf["f"]), "fleet": id, "into": tid})
			for o in fleets(st):
				if int(o.get("join", -1)) == id:
					o["join"] = tid


# ------------------------------------------------------------ sea battles ---

## A sea battle at cell c: fleet `mover` stepped into the zone of `foes`
## (fleets at war with it). Every fleet of either side within FLEET_ZONE of
## c fights; auto-resolved at once (resolve()). Returns the ids involved.
static func sea_battle(st: Dictionary, mover: Dictionary, foes: Array, c: int) -> Dictionary:
	var f := int(mover["f"])
	var att: Array = []
	var dfn: Array = []
	for e in fleets(st):
		if not CGrid.within_m(c, cell(e), FLEET_ZONE) and e != mover:
			continue
		if e.has("busy") or (docked(e) >= 0 and e != mover):
			continue  # (N3a) in a pending sea battle already; (Docking) behind the mole
		if CState.friendly(st, f, int(e["f"])):
			att.append(e)
		elif foes.has(e) or (CState.at_war(st, f, int(e["f"])) and not spared(st, f, int(e["f"]))):
			dfn.append(e)
	var ids := {}
	for e in att + dfn:
		ids[int(e["id"])] = 1
		_drop_voyage(e)
		e.erase("route")
		e.erase("rgoal")
		e["moved"] = 1
	if dfn.is_empty():
		return ids
	if _with_human(st, att + dfn):
		_pending(st, att, dfn, c)  # (N3a) fought in real time or auto-resolved by the player
	else:
		resolve(st, att, dfn, c)
	return ids


static func _with_human(st: Dictionary, list: Array) -> bool:
	for fl in list:
		if CState.is_human(st, int(fl["f"])):
			return true
	return false


## (N3a) A pending sea battle: a battle record ("sea": 1) with the fleets
## of each side ("af", "df"), every faction with a fleet in it ("sf", for
## the server's bookkeeping), the sea cell (x, y) and the nearest region
## (r, for its name); the fleets stay busy until it is resolved.
static func _pending(st: Dictionary, att: Array, dfn: Array, c: int) -> void:
	var af: Array = []
	var df: Array = []
	var sf: Array = []
	for k in 2:
		for fl in (att if k == 0 else dfn):
			(af if k == 0 else df).append(int(fl["id"]))
			fl["busy"] = 1
			if not sf.has(int(fl["f"])):
				sf.append(int(fl["f"]))
	sf.sort()
	var b := {"id": int(st["next_battle"]), "sea": 1, "kind": "sea", "r": near_region(c), "turn": int(st["turn"]),
		"att": [], "def": [], "reinf": [], "att_f": int(att[0]["f"]), "def_f": int(dfn[0]["f"]), "settlement": 0,
		"x": CGrid.cx(c), "y": CGrid.cy(c), "af": af, "df": df, "sf": sf}
	CWeather.set_on(st, b)  # (the battle's weather: a rule since 2026-11-09)
	st["next_battle"] = int(st["next_battle"]) + 1
	(st["battles"] as Array).append(b)
	_rules().event(st, {"k": "sea_pending", "x": CGrid.cx(c), "y": CGrid.cy(c), "f": int(att[0]["f"]),
		"to": int(dfn[0]["f"]), "battle": int(b["id"])})


## The region of the land cell nearest sea cell c (ties: the lowest cell),
## for a sea battle's name ("off Havana"); 0 when there is none near.
static func near_region(c: int) -> int:
	for rad in range(1, CGrid.m(16)):
		var best := -1
		var bd := INF
		for j in CGrid.disc(c, rad):
			if is_sea(j) or CGrid.region(j) < 0:
				continue
			var d := CGrid.d2(j, c)
			if d < bd or (d == bd and j < best):
				bd = d
				best = j
		if best >= 0:
			return CGrid.region(best)
	return 0


static func _side_power(st: Dictionary, side: Array, defending: bool) -> int:
	var p := 0
	for fl in side:
		p += power(fl) * (100 + _capt().fear_pct(st, fl)) / 100  # (N2b) a captain's fear
	if defending and not side.is_empty():
		var best := 0
		for fl in side:
			var r := port_of(st, fl, int(fl["f"]))
			if r >= 0:
				best = maxi(best, PORT_DEF_PCT + PORT_WALL_PCT * CState.walls(st, r))
		if best > 0:
			p = p * best / 100
	return p


## Auto-resolve a sea battle between fleets att and dfn at cell c (the
## formula: power x a roll each; the loser's ships are sunk or taken by its
## margin, the winner's damaged by the loser's share; fleets without ships
## sink with everyone aboard; troops beyond what the survivors carry drown;
## the loser's fleets fall back). Event "sea_battle".
static func resolve(st: Dictionary, att: Array, dfn: Array, c: int) -> void:
	var pa := _side_power(st, att, false)
	var pd := _side_power(st, dfn, true)
	var va := pa * (ROLL_MIN + CState.rand(st, ROLL_SPAN)) / 100
	var vd := pd * (ROLL_MIN + CState.rand(st, ROLL_SPAN)) / 100
	var att_won := va > vd
	_att_won = att_won
	var win: Array = att if att_won else dfn
	var lose: Array = dfn if att_won else att
	var wv := va if att_won else vd
	var lv := vd if att_won else va
	var share := wv * 100 / maxi(wv + lv, 1)
	var wf := int(win[0]["f"]) if not win.is_empty() else -1
	var pirate: bool = _csea().pirate(wf)
	var cap_pct := PIRATE_CAPTURE_PCT if pirate else CAPTURE_PCT
	var lost: Array = []   # [faction, ship key, 0 sunk / 1 taken]
	var prizes: Array = []
	var gold := 0          # prize money (N2: the captor's plunder)
	var treasure := 0      # treasure galleons taken
	var loss_pct := clampi(LOSS_BASE + 2 * (share - 50), LOSS_BASE, LOSS_MAX)
	# (N2b) A Feared captain among the winners: his foes strike sooner.
	var wcap: Dictionary = _capt().top_of(st, win)
	var wtier := 0
	for fl in win:
		wtier = maxi(wtier, _capt().fleet_tier(st, fl))  # (batch 3: a sea captain aboard steps his fleet's up)
	if wtier >= 2:
		loss_pct = mini(loss_pct + int(CData.ship_const("STRIKE_LOSS", 0)), LOSS_MAX)
		cap_pct += int(CData.ship_const("STRIKE_TAKEN", 0))
	for fl in lose:
		var keep: Array = []
		var lp := loss_pct
		if _csea().pirate(int(fl["f"])):
			lp = lp * int(CData.ship_const("PIRATE_ESCAPE_PCT", 100)) / 100  # (N2) pirates scatter
		for s in fl["ships"]:
			var row := CData.ship_row(str(s["t"]))
			if CState.rand(st, 100) < lp:
				var cp := cap_pct
				if int(s.get("g", 0)) > 0:
					cp = maxi(cp, int(CData.ship_const("TREASURE_TAKEN_PCT", cap_pct)))
				var taken := int(row.get("oars", 0)) == 0 and CState.rand(st, 100) < cp
				lost.append([int(fl["f"]), str(s["t"]), 1 if taken else 0])
				if taken:
					var pz := {"t": str(s["t"]), "h": TAKEN_PCT, "c": TAKEN_PCT}
					if s.has("nm"):
						pz["nm"] = str(s["nm"])  # (N2b) a named galleon keeps her name
					prizes.append(pz)
					if wf >= 0:
						var pm: Array = _csea().prize_money(st, wf, int(fl["f"]), [s], c, str(wcap.get("nm", "")))
						gold += int(pm[0])
						treasure += int(pm[1])
				elif int(s.get("g", 0)) > 0:
					_csea().wreck(st, s, c, "battle", wf)  # (N2b) her treasure goes down with her
				continue
			s["h"] = int(s["h"]) - 15 - CState.rand(st, 25)
			s["c"] = maxi(int(s["c"]) - 10 - CState.rand(st, 20), 5)
			if int(s["h"]) <= 0:
				lost.append([int(fl["f"]), str(s["t"]), 0])
				if int(s.get("g", 0)) > 0:
					_csea().wreck(st, s, c, "battle", wf)
				continue
			keep.append(s)
		fl["ships"] = keep
	var dmg := (100 - share) * 6 / 10
	for fl in win:
		var keep2: Array = []
		for s in fl["ships"]:
			s["h"] = int(s["h"]) - dmg - CState.rand(st, 10)
			s["c"] = maxi(int(s["c"]) - dmg / 2 - CState.rand(st, 8), 5)
			if int(s["h"]) <= 0:
				lost.append([int(fl["f"]), str(s["t"]), 0])
				if int(s.get("g", 0)) > 0:
					_csea().wreck(st, s, c, "battle", -1)
				continue
			keep2.append(s)
		fl["ships"] = keep2
	if not win.is_empty() and not prizes.is_empty():
		(win[0]["ships"] as Array).append_array(prizes)
	var sunk: Array = []   # [faction, army id, units]
	for fl in att + dfn:
		_sink_extra(st, fl, sunk)
	var gone: Array = []
	for fl in att + dfn:
		if (fl["ships"] as Array).is_empty():
			gone.append(fl)
	for fl in lose:
		if not gone.has(fl):
			_fall_back(st, fl, c, win)
	_capt().after_battle(st, win, lose, gone, prizes.size(), treasure, c)  # (N2b) fame, and the fate of the beaten
	for fl in gone:
		(st["fleets"] as Array).erase(fl)
	var af: Array = []
	var df: Array = []
	var aid: Array = []
	var did: Array = []
	for fl in att:
		aid.append(int(fl["id"]))
		if not af.has(int(fl["f"])):
			af.append(int(fl["f"]))
	for fl in dfn:
		did.append(int(fl["id"]))
		if not df.has(int(fl["f"])):
			df.append(int(fl["f"]))
	var stats: Dictionary = st["stats"]
	stats["sea_battles"] = int(stats.get("sea_battles", 0)) + 1
	var ev := {"k": "sea_battle", "x": CGrid.cx(c), "y": CGrid.cy(c), "att": af, "def": df, "af": aid,
		"df": did, "won": 0 if att_won else 1, "pa": pa, "pd": pd, "lost": lost, "taken": prizes.size(),
		"sunk": sunk, "auto": 1}
	if gold > 0:
		ev["gold"] = gold
	if treasure > 0:
		ev["treasure"] = treasure
	_rules().event(st, ev)


## (N3a) Resolve pending sea battle b with an outcome: "formula" (or any
## mode but "fought" / "forfeit": the auto-resolve formula, resolve()), or
## the real-time battle's (campaign/cseabattle.gd outcome_from_result):
## each ship's fate (afloat / sunk / taken / escaped) and hull and crew %,
## the troops' share left per fleet. A taken ship joins the captor side's
## first fleet in the battle with what hull she has and a prize crew
## (TAKEN_PCT), and pays prize money (and her treasure); a sunk treasure
## ship leaves a wreck; troops beyond what a fleet's survivors carry drown;
## the beaten side's fleets fall back; captains gain fame or meet their
## fate. The caller (CRules.apply_outcome) removes the battle record.
static func apply_sea(st: Dictionary, b: Dictionary, outcome: Dictionary) -> void:
	var c := CGrid.at(int(b["x"]), int(b["y"]))
	var att: Array = []
	var dfn: Array = []
	for k in 2:
		for id in b["af" if k == 0 else "df"]:
			var fl := fleet(st, int(id))
			if not fl.is_empty():
				fl.erase("busy")
				if not (fl["ships"] as Array).is_empty():
					(att if k == 0 else dfn).append(fl)
	if att.is_empty() or dfn.is_empty():
		if b.has("land") and not att.is_empty():
			_land_after(st, b, true)  # (2026-11-02) nobody is left to stop the landing
		return
	var mode := str(outcome.get("mode", "formula"))
	if (mode == STAND_OFF or mode == SUPPORT) and can_stand_off(st, b):
		_stand_off(st, b, dfn, mode == SUPPORT)
		return
	if mode != "fought" and mode != "forfeit":
		resolve(st, att, dfn, c)
	else:
		_apply_fought(st, att, dfn, c, outcome)
	if b.has("land"):
		_land_after(st, b, _att_won)  # (2026-11-02) a contested landing: ashore if the landing side won


## (2026-11-05) The defender's choice at a contested landing (the pending
## sea battle carrying "land"): fight at sea (the battle, fought or
## auto-resolved) or stand off: an outcome of mode STAND_OFF. True when
## pending battle b carries a landing and a human faction holds a fleet on
## the defending side (an AI defender chose already: CAIFleet.fights_landing).
static func can_stand_off(st: Dictionary, b: Dictionary) -> bool:
	if not b.has("sea") or not b.has("land"):
		return false
	for id in b.get("df", []):
		var fl := fleet(st, int(id))
		if not fl.is_empty() and CState.is_human(st, int(fl["f"])):
			return true
	return false


## (2026-11-05) A stand-off: no battle. The defending fleets that cast off
## from the port (b["dock"]) lie in it again where they still may dock (a
## guard met on the way in stays where it is); the troops land as after a
## won battle (_land_after, how "stood_off"); nobody is hurt, no sea battle
## is counted.
static func _stand_off(st: Dictionary, b: Dictionary, dfn: Array, support: bool = false) -> void:
	var lr := CGrid.region(int((b["land"] as Array)[1]))
	for row in b.get("dock", []):
		var e := fleet(st, int(row[0]))
		var r := int(row[1])
		if e.is_empty() or r < 0 or not dfn.has(e) or not can_dock(st, int(e["f"]), r):
			continue
		e["in"] = r
		if support and lr >= 0:
			set_shore(st, e, lr, int(b.get("turn", st["turn"])))  # (2026-11-05: the land battle for the region that follows)
	_land_after(st, b, true, "supported" if support else "stood_off")


static func _apply_fought(st: Dictionary, att: Array, dfn: Array, c: int, outcome: Dictionary) -> void:
	var att_won := int(outcome.get("winner", 1)) == 0
	_att_won = att_won
	var pa := _side_power(st, att, false)
	var pd := _side_power(st, dfn, true)
	var win: Array = att if att_won else dfn
	var lose: Array = dfn if att_won else att
	var lost: Array = []    # [faction, ship key, 0 sunk / 1 taken]
	var gold := 0
	var treasure := 0
	var prizes := 0
	var prize_for := [[], []]  # per captor side: prize ship dicts
	var victims := [[], []]    # per captor side: [victim faction, ship dict]
	var gone_ships := {}       # fleet id -> {index: 1} ships that leave the fleet
	for row in outcome.get("ships", []):
		var fl := fleet(st, int(row[0]))
		var k := int(row[1])
		if fl.is_empty() or k < 0 or k >= (fl["ships"] as Array).size():
			continue
		var sh: Dictionary = fl["ships"][k]
		var fate := int(row[2])
		var side := 0 if att.has(fl) else 1
		if fate == 1 or fate == 2:
			var gs: Dictionary = gone_ships.get(int(fl["id"]), {})
			gs[k] = 1
			gone_ships[int(fl["id"])] = gs
		if fate == 1:
			lost.append([int(fl["f"]), str(sh["t"]), 0])
			if int(sh.get("g", 0)) > 0:
				_csea().wreck(st, sh, c, "battle", int((dfn if side == 0 else att)[0]["f"]))
			continue
		if fate == 2:
			lost.append([int(fl["f"]), str(sh["t"]), 1])
			var pz := {"t": str(sh["t"]), "h": clampi(int(row[3]), 15, 100), "c": TAKEN_PCT}
			for key in ["nm", "g", "cap"]:
				if sh.has(key):
					pz[key] = sh[key]
			prize_for[1 - side].append(pz)
			victims[1 - side].append([int(fl["f"]), sh])
			continue
		sh["h"] = clampi(int(row[3]), 1, 100)
		sh["c"] = clampi(int(row[4]), 5, 100)
	for fl in att + dfn:
		var gs2: Dictionary = gone_ships.get(int(fl["id"]), {})
		if gs2.is_empty():
			continue
		var keep: Array = []
		var list: Array = fl["ships"]
		for k2 in list.size():
			if not gs2.has(k2):
				keep.append(list[k2])
		fl["ships"] = keep
	# Prizes to the captor side's first fleet still afloat (else they are burnt).
	for side2 in 2:
		var cap_side: Array = att if side2 == 0 else dfn
		var into := {}
		for fl in cap_side:
			if not (fl["ships"] as Array).is_empty():
				into = fl
				break
		if into.is_empty() or (prize_for[side2] as Array).is_empty():
			continue
		var cf := int(into["f"])
		var cap: Dictionary = _capt().of_fleet(st, int(into["id"]))
		for i in (prize_for[side2] as Array).size():
			var pz2: Dictionary = prize_for[side2][i]
			var vic: Array = victims[side2][i]
			var pm: Array = _csea().prize_money(st, cf, int(vic[0]), [vic[1]], c, str(cap.get("nm", "")))
			gold += int(pm[0])
			treasure += int(pm[1])
			pz2.erase("g")  # (the treasure is paid out)
			pz2.erase("cap")
			(into["ships"] as Array).append(pz2)
			prizes += 1
	# Troops aboard lost in the fighting (boardings, raking), then drowned.
	for tl in outcome.get("troops", []):
		var fl2 := fleet(st, int(tl[0]))
		var pct := clampi(int(tl[1]), 0, 100)
		if fl2.is_empty() or pct >= 100:
			continue
		for a in fl2["carry"]:
			for u in a["units"]:
				u["n"] = maxi(int(u["n"]) * pct / 100, 1)
	var sunk: Array = []
	for fl in att + dfn:
		_sink_extra(st, fl, sunk)
	var gone: Array = []
	for fl in att + dfn:
		if (fl["ships"] as Array).is_empty():
			gone.append(fl)
	for fl in lose:
		if not gone.has(fl):
			_fall_back(st, fl, c, win)
	_capt().after_battle(st, win, lose, gone, prizes, treasure, c)
	for fl in gone:
		(st["fleets"] as Array).erase(fl)
	var af: Array = []
	var df: Array = []
	var aid: Array = []
	var did: Array = []
	for fl in att:
		aid.append(int(fl["id"]))
		if not af.has(int(fl["f"])):
			af.append(int(fl["f"]))
	for fl in dfn:
		did.append(int(fl["id"]))
		if not df.has(int(fl["f"])):
			df.append(int(fl["f"]))
	var stats: Dictionary = st["stats"]
	stats["sea_battles"] = int(stats.get("sea_battles", 0)) + 1
	stats["sea_fought"] = int(stats.get("sea_fought", 0)) + 1
	var ev := {"k": "sea_battle", "x": CGrid.cx(c), "y": CGrid.cy(c), "att": af, "def": df, "af": aid,
		"df": did, "won": 0 if att_won else 1, "pa": pa, "pd": pd,
		"lost": lost, "taken": prizes, "sunk": sunk, "auto": 0, "fought": 1}
	if str(outcome.get("mode", "")) == "forfeit":
		ev["forfeit"] = 1
	if gold > 0:
		ev["gold"] = gold
	if treasure > 0:
		ev["treasure"] = treasure
	_rules().event(st, ev)


## Troops beyond what fleet fl's ships now carry drown (the last aboard
## first; a fleet without ships loses everyone): [faction, army id, units]
## appended to `sunk`.
static func _sink_extra(st: Dictionary, fl: Dictionary, sunk: Array) -> void:
	var cap := capacity(fl)
	var carry: Array = fl["carry"]
	while not carry.is_empty() and carried_units(fl) > cap:
		var a: Dictionary = carry.pop_back()
		sunk.append([int(a["f"]), int(a["id"]), CState.unit_count(a)])
		_rules().event(st, {"k": "army_sunk", "f": int(a["f"]), "army": int(a["id"]), "units": CState.unit_count(a)})


## The beaten fleet fl falls back: the sea cell within RETREAT_R of the
## battle's cell c farthest from it, outside the winners' zones (ties by
## cell index); it stays when there is none.
static func _fall_back(_st: Dictionary, fl: Dictionary, c: int, win: Array) -> void:
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))
	var coast := coastal(fl)
	var best := -1
	var bd := -1
	for j in CGrid.disc_m(cell(fl), RETREAT_R):
		if not is_sea(j) or (coast and coast_dist(j) > lim):
			continue
		var ok := true
		for e in win:
			if CGrid.within_m(cell(e), j, FLEET_ZONE):
				ok = false
				break
		if not ok:
			continue
		var d := CGrid.d2(j, c)
		if d > bd:
			bd = d
			best = j
	if best >= 0:
		place(fl, best)


# ------------------------------------------------------------ end of turn ---

## End of turn: ships ordered this turn are launched (they join a fleet of
## ours at the dock, else form one), enemy fleets within each other's zone
## fight (N2), fleets in an own port are repaired (more in a pirate haven),
## fleets at sea lose crew (scurvy), the fleets of dead factions go;
## every fleet may sail again.
static func end_of_turn(st: Dictionary) -> void:
	if not on(st):
		return
	for r in CData.region_count():
		var rs: Dictionary = st["regions"][r]
		if not rs.has("sq"):
			continue
		var o := int(rs["owner"])
		var q: Array = rs["sq"]
		rs.erase("sq")
		if o < 0 or dock(r) < 0:
			continue
		for key in q:
			var ship := {"t": str(key), "h": 100, "c": 100}
			var into := {}
			for fl in fleets(st):
				if int(fl["f"]) == o and docked(fl) == r and not fl.has("sto"):
					into = fl  # (Docking) the fleet lying docked here first
					break
			if into.is_empty():
				for fl in fleets(st):
					if int(fl["f"]) == o and CGrid.cheb(cell(fl), dock(r)) <= 1 and not fl.has("sto"):
						into = fl  # (a story campaign's own fleets, "sto", take no new ships)
						break
			if into.is_empty():
				into = _new_fleet(st, o, dock(r), [ship])
				dock_at(into, r)  # (Docking)
			else:
				(into["ships"] as Array).append(ship)
			_rules().event(st, {"k": "ship_built", "f": o, "r": r, "ship": str(key), "fleet": int(into["id"])})
	# Enemy fleets lying within each other's zone (a war declared, a ship
	# launched beside an enemy) fight now, the lowest id attacking; so no
	# fleet stays penned inside an enemy's zone.
	var ids: Array[int] = []
	for fl in fleets(st):
		ids.append(int(fl["id"]))
	for id in ids:
		var fl := fleet(st, id)
		if fl.is_empty() or (fl["ships"] as Array).is_empty() or fl.has("busy") or docked(fl) >= 0:
			continue
		var foes: Array = []
		for e in fleets(st):
			if not (e["ships"] as Array).is_empty() and not e.has("busy") and docked(e) < 0 and CState.at_war(st, int(fl["f"]), int(e["f"])) \
					and CGrid.within_m(cell(fl), cell(e), FLEET_ZONE) and not spared(st, int(fl["f"]), int(e["f"])):
				foes.append(e)
		if not foes.is_empty():
			sea_battle(st, fl, foes, cell(fl))
	var keep: Array = []
	for fl in fleets(st):
		var f := int(fl["f"])
		if not CState.alive(st, f) or (fl["ships"] as Array).is_empty():
			continue
		var dkr := docked(fl)
		if dkr >= 0 and not can_dock(st, f, dkr):
			fl.erase("in")  # (Docking) the port is not ours nor friendly any more: cast off
			dkr = -1
		var r := dkr if dkr >= 0 else port_of(st, fl, f)
		if r < 0 and _csea().pirate(f):
			r = _csea().patron_port(st, fl)  # (N2) privateers refit in their patron's ports
		var haven := 0
		if dkr >= 0 and _csea().pirate(f):
			haven = int(CData.ship_const("HAVEN_REPAIR", 0))  # (N2: a pirate haven; docked)
		for s in fl["ships"]:
			if r >= 0:
				# (Docking) the yard works on ships at its quay; lying off the port the crews put in at the beach.
				var add := REPAIR
				if dkr >= 0:
					add += REPAIR_YARD * CState.building(st, r, CData.SHIPYARD) + haven
				s["h"] = mini(int(s["h"]) + add, 100)
				s["c"] = mini(int(s["c"]) + add, 100)
			elif int(s["c"]) > SCURVY_FLOOR:
				s["c"] = maxi(int(s["c"]) - SCURVY, SCURVY_FLOOR)
		fl["moved"] = 0
		if fl.has("lw") and (int(st["turn"]) >= int(fl["lw"][0]) + 2 or cell(fl) != int(fl["lw"][2])):
			fl.erase("lw")  # (2026-11-02) seen after its landing this turn and the next only, where it landed them
		if fl.has("sh") and int(st["turn"]) >= int(fl["sh"][1]) + 1:
			# (2026-11-05) The support of the shore lasts the turn it was chosen and the next; while a siege of the town goes
			# on (the landed army sat down before it) and she lies off it, it is renewed for the assault that ends it.
			if _shore_siege(st, fl):
				fl["sh"] = [int(fl["sh"][0]), int(st["turn"])]
			else:
				fl.erase("sh")
		keep.append(fl)
	st["fleets"] = keep


## (Docking) Port r has fallen to faction f (CRules._capture): the fleets
## docked there that are not friendly to f put to sea (2026-11-02): cast off
## onto the open sea cell nearest the dock within PORT_CELLS of it outside
## every zone of a fleet at war with them (put_to_sea_cell), ships, crews and
## troops aboard kept (event "fleet_to_sea" {f, by, r, fleet, ships, units, x,
## y}). Only a fleet with no such cell is a prize: its ships join (or form) a
## fleet of f's docked at r at TAKEN_PCT hull and crew (event "fleet_taken" {f,
## from, r, ships, fleet, why "penned"}); the troops aboard are destroyed
## (event "destroyed"). Fleets that are friendly to f are cast off.
static func take_docked(st: Dictionary, r: int, f: int) -> void:
	if not on(st):
		return
	var ids: Array[int] = []
	for fl in fleets(st):
		if docked(fl) == r:
			ids.append(int(fl["id"]))
	for id in ids:
		var fl := fleet(st, id)
		var g := int(fl["f"])
		if CState.friendly(st, f, g):
			if not can_dock(st, g, r):
				fl.erase("in")
			continue
		var n := (fl["ships"] as Array).size()
		var sea := put_to_sea_cell(st, fl)
		if sea >= 0:
			fl.erase("in")
			fl.erase("dk")
			place(fl, sea)
			_rules().event(st, {"k": "fleet_to_sea", "f": g, "by": f, "r": r, "fleet": id, "ships": n, "units": carried_units(fl),
				"x": CGrid.cx(sea), "y": CGrid.cy(sea)})
			continue
		for a in fl["carry"]:
			_rules().event(st, {"k": "destroyed", "f": g, "r": r, "army": int(a["id"]), "men": CState.men(a)})
		fl["carry"] = []
		var into := {}
		for e in fleets(st):
			if int(e["f"]) == f and docked(e) == r and not e.has("sto") and not e.has("flota") and not e.has("busy"):
				into = e
				break
		var prizes: Array = []
		for s in fl["ships"]:
			var pz := {"t": str(s["t"]), "h": TAKEN_PCT, "c": TAKEN_PCT}
			for key in ["nm", "g", "cap"]:
				if s.has(key):
					pz[key] = s[key]
			prizes.append(pz)
		_capt().fleet_lost(st, fl, "battle", f, cell(fl))
		(st["fleets"] as Array).erase(fl)
		if prizes.is_empty():
			continue
		if into.is_empty() and dock(r) >= 0:
			into = _new_fleet(st, f, dock(r), [])
			dock_at(into, r)
		if into.is_empty():
			continue
		(into["ships"] as Array).append_array(prizes)
		_rules().event(st, {"k": "fleet_taken", "f": f, "from": g, "r": r, "ships": n, "fleet": int(into["id"]), "why": "penned"})


## (2026-11-02) Where fleet fl, docked in a port that has fallen, puts to sea:
## the open sea cell within PORT_CELLS of its cell nearest it (ties by cell
## index; its own cell first) that lies in no zone of a fleet at war with its
## owner (not docked, not in a pending battle, with ships, not spared) and,
## for a coastal fleet, within COASTAL_CELLS of land; -1 none (penned in).
static func put_to_sea_cell(st: Dictionary, fl: Dictionary) -> int:
	var g := int(fl["f"])
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))
	var coast := coastal(fl)
	var foes: Array = []
	for e in fleets(st):
		if e != fl and CState.at_war(st, g, int(e["f"])) and docked(e) < 0 and not e.has("busy") \
				and not (e["ships"] as Array).is_empty() and not spared(st, g, int(e["f"])):
			foes.append(e)
	var c0 := cell(fl)
	var best := -1
	var bd := INF
	for j in CGrid.disc_m(c0, PORT_CELLS):
		if not is_sea(j) or CGrid.cheb(j, c0) > CGrid.m(PORT_CELLS) or (coast and coast_dist(j) > lim):
			continue
		var free := true
		for e in foes:
			if CGrid.within_m(cell(e), j, FLEET_ZONE):
				free = false
				break
		if not free:
			continue
		var d := CGrid.d2(j, c0)
		if d < bd or (d == bd and j < best):
			bd = d
			best = j
	return best


## Faction f is eliminated: its fleets go down with it.
static func drop_faction(st: Dictionary, f: int) -> void:
	if not on(st):
		return
	var keep: Array = []
	for fl in fleets(st):
		if int(fl["f"]) != f:
			keep.append(fl)
	st["fleets"] = keep


## The last turn's fleet steps (the replay): [[fleet id, cell], ...].
static func last_steps(st: Dictionary) -> Array:
	var out: Array = []
	for e in st.get("events", []):
		if str(e.get("k", "")) == "fmoves" and int(e["turn"]) == int(st["turn"]) - 1:
			out.append_array(e["steps"])
	return out


# ------------------------------------------------- support the shore ---
# (2026-11-05) docs/design/campaign_rules.md "Support the shore (as built,
# 2026-11-05)"; the battle: docs/design/battle_sim.md "A fleet at the shore".

## The active pack's fleets may support the shore (its ships script's SHORE_SUPPORT; the West's).
static func shore_on() -> bool:
	return int(CData.ship_const("SHORE_SUPPORT", 0)) != 0


## The port region whose town lies within SHORE_CELLS of fleet fl (the nearest; ties the lowest), -1 none.
static func shore_region(fl: Dictionary) -> int:
	var c := cell(fl)
	var best := -1
	var bd := INF
	for r in CData.region_count():
		if not CData.is_port(r):
			continue
		var sc := CGrid.site(r)
		if sc < 0:
			continue
		var d := CGrid.cheb(c, sc)
		if d <= CGrid.m(SHORE_CELLS) and d < bd:
			best = r
			bd = d
	return best


## Fleet fl supports the shore of region r from turn `turn` (this turn and the next): it stays where it lies.
static func set_shore(st: Dictionary, fl: Dictionary, r: int, turn: int) -> void:
	if fl.is_empty() or r < 0:
		return
	_drop_voyage(fl)
	fl.erase("route")
	fl.erase("rgoal")
	fl["sh"] = [r, turn]
	_rules().event(st, {"k": "shore_set", "f": int(fl["f"]), "fleet": int(fl["id"]), "r": r})


## (2026-11-05) Fleet fl supporting the shore lies off a town under a siege in which its faction takes a side (the
## besiegers' or the town's): its support is kept for the assault (end_of_turn).
static func _shore_siege(st: Dictionary, fl: Dictionary) -> bool:
	var r := int(fl["sh"][0])
	var sg := CState.siege_at(st, r)
	if sg.is_empty() or CGrid.site(r) < 0 or CGrid.cheb(cell(fl), CGrid.site(r)) > CGrid.m(SHORE_CELLS):
		return false
	var f := int(fl["f"])
	return CState.friendly(st, f, int(sg["f"])) or CState.friendly(st, f, CState.owner(st, r))


## The region fleet fl supports the shore of now (its "sh" this turn or the turn after it was chosen), -1 none.
static func supporting(st: Dictionary, fl: Dictionary) -> int:
	if not fl.has("sh") or int(st["turn"]) > int(fl["sh"][1]) + 1:
		return -1
	return int(fl["sh"][0])


## "" if faction f's fleet fid may support the shore where it lies (the order fshore; the view's button): a fleet
## of its own with ships, not in a pending battle, not the flota nor a story fleet, off a port town (shore_region)
## that is its own or a friend's (the defence) or an enemy's at war (the attack).
static func shore_check(st: Dictionary, f: int, fid: int) -> String:
	if not shore_on():
		return "no support from the sea here"
	var fl := fleet(st, fid)
	if fl.is_empty() or int(fl["f"]) != f or (fl["ships"] as Array).is_empty():
		return "no such fleet"
	if fl.has("busy"):
		return "in a sea battle"
	if fl.has("flota") or fl.has("sto"):
		return "it sails by other orders"
	var r := shore_region(fl)
	if r < 0:
		return "no port town within reach of her guns"
	var o := CState.owner(st, r)
	if o >= 0 and not CState.friendly(st, f, o) and not CState.at_war(st, f, o):
		return "not at war with the town's owner"
	return ""


## Order fshore {fleet, on (1, or 0 to call it off)}.
static func _fshore(st: Dictionary, f: int, o: Dictionary) -> String:
	var fl := fleet(st, int(o.get("fleet", -1)))
	if int(o.get("on", 1)) == 0:
		if fl.is_empty() or int(fl["f"]) != f:
			return "no such fleet"
		fl.erase("sh")
		return ""
	var why := shore_check(st, f, int(o.get("fleet", -1)))
	if why != "":
		return why
	set_shore(st, fl, shore_region(fl), int(st["turn"]))
	return ""


## A new land battle b (CTurn.resolve_turn, with its reinforcements): the ships of the fleets supporting the shore
## of its region, within SHORE_CELLS of the town and friendly to one of its sides, as its "shore" [[fleet, ship
## index, ship key, campaign side]] (fleets by id, ships in order, SHORE_MAX a side). A battle away from the water
## (a sally, a relief, an interception: not a settlement battle, or a town that is no port) takes none: the fleet
## is told ("shore_inland") and keeps its choice for the next.
static func mark_shore(st: Dictionary, b: Dictionary) -> void:
	if not shore_on() or not on(st) or b.has("sea") or b.has("shore"):
		return
	var r := int(b["r"])
	var site := CGrid.site(r)
	var rows: Array = []
	var n := [0, 0]
	for fl in fleets(st):
		if supporting(st, fl) != r or fl.has("busy") or (fl["ships"] as Array).is_empty():
			continue
		if site < 0 or CGrid.cheb(cell(fl), site) > CGrid.m(SHORE_CELLS):
			continue
		var f := int(fl["f"])
		var cs := 0 if CState.friendly(st, f, int(b["att_f"])) else (1 if CState.friendly(st, f, int(b["def_f"])) else -1)
		if cs < 0:
			continue
		if int(b.get("settlement", 1)) == 0 or not CData.is_port(r):
			_rules().event(st, {"k": "shore_inland", "f": f, "fleet": int(fl["id"]), "r": r})
			continue
		var ships: Array = fl["ships"]
		for k in ships.size():
			if n[cs] >= SHORE_MAX:
				break
			rows.append([int(fl["id"]), k, str(ships[k]["t"]), cs])
			n[cs] += 1
	if not rows.is_empty():
		b["shore"] = rows


## Battle b's supporting ships as they stand: [{fl, ship, row (the ship row), cs, k}], those still there.
static func shore_list(st: Dictionary, b: Dictionary) -> Array:
	var out: Array = []
	for row in b.get("shore", []):
		var fl := fleet(st, int(row[0]))
		var k := int(row[1])
		if fl.is_empty() or k < 0 or k >= (fl["ships"] as Array).size():
			continue
		var sh: Dictionary = fl["ships"][k]
		if str(sh["t"]) != str(row[2]):
			continue
		out.append({"fl": fl, "ship": sh, "row": CData.ship_row(str(row[2])), "cs": int(row[3]), "k": k})
	return out


## Ship x's entry for the battle sim's "ships" (Scenarios.ship_entry) on sim side `side`.
static func shore_entry(x: Dictionary, side: int) -> Dictionary:
	var row: Dictionary = x["row"]
	var sh: Dictionary = x["ship"]
	return Scenarios.ship_entry(side, str(sh["t"]), int(row.get("guns", 0)), int(row.get("crew", 0)) * int(sh["c"]) / 100,
		int(sh["h"]), int(row.get("canoe", 0)))


## The auto-resolve's term for battle b's supporting ships, [attackers, defenders] before the cap (CBattle
## side_strengths caps it at SHORE_CAP_PCT % of each side's own strength): a gun pair SHORE_GUN_STR, the landing
## party its men x its row's value a man.
static func shore_strength(st: Dictionary, b: Dictionary) -> Array:
	var s := [0, 0]
	for x in shore_list(st, b):
		var e := shore_entry(x, 0)
		s[int(x["cs"])] += int(e["guns"]) * SHORE_GUN_STR + int(e["men"]) * UT.stat(int(e["ptype"]), "cost")
	return s


## Apply battle b's outcome to its supporting ships (CRules.apply_outcome): outcome "shore" [[fleet, ship index,
## ship key, crew lost, gun deck hit %, shots, men landed, kills, silenced, side]]: each ship loses the crew lost
## (as % of her row's crew) and SHORE_HULL_PCT % of hull per 100 % of her gun deck's hits, neither below
## SHORE_FLOOR; every fleet that was in it stops supporting and is told ("shore_support": men landed, lost, shots,
## kills, silenced guns; "none" 1 when the battle's map had no water for them).
static func apply_shore(st: Dictionary, b: Dictionary, outcome: Dictionary) -> void:
	if not b.has("shore"):
		return
	var per := {}  # fleet id -> [landed, lost, shots, kills, silenced, ships]
	var order: Array = []
	for row in b["shore"]:
		if not per.has(int(row[0])):
			per[int(row[0])] = [0, 0, 0, 0, 0, 0]
			order.append(int(row[0]))
	for o in outcome.get("shore", []):
		var fl := fleet(st, int(o[0]))
		var k := int(o[1])
		if fl.is_empty() or k < 0 or k >= (fl["ships"] as Array).size() or not per.has(int(o[0])):
			continue
		var sh: Dictionary = fl["ships"][k]
		if str(sh["t"]) != str(o[2]):
			continue
		var crew := maxi(int(CData.ship_row(str(o[2])).get("crew", 1)), 1)
		var lost := int(o[3])
		sh["c"] = clampi(int(sh["c"]) - (lost * 100 + crew - 1) / crew, SHORE_FLOOR, 100) if lost > 0 else int(sh["c"])
		if int(o[4]) > 0:
			sh["h"] = clampi(int(sh["h"]) - int(o[4]) * SHORE_HULL_PCT / 100, SHORE_FLOOR, 100)
		var a: Array = per[int(o[0])]
		a[0] += int(o[6])
		a[1] += lost
		a[2] += int(o[5])
		a[3] += int(o[7])
		a[4] += int(o[8])
		a[5] += 1
	var r := int(b["r"])
	for id in order:
		var fl := fleet(st, int(id))
		if fl.is_empty():
			continue
		fl.erase("sh")
		var a: Array = per[int(id)]
		var ev := {"k": "shore_support", "f": int(fl["f"]), "fleet": int(id), "r": r, "landed": int(a[0]),
			"lost": int(a[1]), "fired": int(a[2]), "kills": int(a[3]), "silenced": int(a[4]), "ships": int(a[5])}
		if int(outcome.get("shore_none", 0)) != 0:
			ev["none"] = 1
		_rules().event(st, ev)
