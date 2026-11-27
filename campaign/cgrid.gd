extends RefCounted
## The campaign nav grid (state format 6, the continuous overworld): static
## data generated from the map (the active pack's CData.GRID; Rome:
## campaign/data/grid_data.gd, written by
## tools/campaign_grid.gd) plus the searches the rules, the AI and the view
## share. Pure data and integer maths: no state, no Nodes, deterministic
## (fixed neighbour order, ties by cell index).
##
## A cell is an int index y * W + x; cells are square on the map (CELL_PX
## map pixels; the map view draws cell c at (x + 0.5, y + 0.5) * CELL_PX).
## Per cell: the region it belongs to (-1 sea, -2 unclaimed land: both
## impassable), its landmass, its terrain kind (the region's, or the
## grid's hill / ridge override) and its movement cost (CData.GRID_COST by
## that kind, + GRID_WOODS in heavy woods; a road cell GRID_ROAD, never more
## than its terrain; OVERRIDES set a cost directly, last). Steps are
## 8-connected within one landmass; a diagonal costs 14/10 of the cell it
## enters and needs one of its two orthogonal cells passable (no squeezing
## through a corner). Rivers (roads, rivers and hills, 2026-10-09): a step
## across a river edge (the grid's RIVER masks) is impossible, except the
## crossings' steps (CROSS): a ford costs the cell entered + GRID_FORD, a
## bridge just the cell; a diagonal across a river is never a step (the
## grid tool marks it). Sea lanes join the port cells of CData.SEA_LANES
## (embark with full points, using them all); not in a pack with ships
## (CData.ships_on: armies cross on fleets, campaign/cfleet.gd).
##
## Searches use g = turn * full + (full - points left), which orders
## positions by (turn reached, most points left): exactly the movement rule
## (a step that costs more than the points left waits for the next turn).

const CData := preload("res://campaign/cdata.gd")

const INF := 1 << 30
## Neighbour order (fixed): N, NE, E, SE, S, SW, W, NW.
const DX: Array[int] = [0, 1, 1, 1, 0, -1, -1, -1]
const DY: Array[int] = [-1, -1, 0, 1, 1, 1, 0, -1]

static var _n := 0
static var _reg: PackedInt32Array = []
static var _mass: PackedInt32Array = []
static var _cost: PackedInt32Array = []
static var _nb: PackedInt32Array = []    # n * 8: neighbour cell or -1
static var _nbc: PackedInt32Array = []   # n * 8: step cost
static var _links := {}                  # port cell -> Array of [cell, region]
static var _cells: Array = []            # per region: PackedInt32Array of its cells
static var _terr: PackedInt32Array = []  # terrain kind per cell (-1 impassable)
static var _ovr: PackedByteArray = []    # 1: the kind is the grid's hill / ridge override
static var _road: PackedByteArray = []   # 1: a road cell
static var _rmask: PackedInt32Array = [] # bit k: the step in direction k crosses a river
static var _cross := {}                  # a * n + b (both orders) -> crossing id
static var _cross_list: Array = []       # per crossing id: [a, b, kind]
static var _fields := {}                 # memo: static distance fields
static var last_nodes := 0
static var _hl: PackedByteArray = []     # 1: a port cell with sea lane links (_links has it): a byte test in the searches
static var _nbc_max := 0                 # the largest step cost in _nbc (the field's bucket ring)
static var _nbcw_max := 0                # ... in _nbcw
## The active pack's grid (CData.GRID): size, cell size and the settlement,
## port and camp cells per region, set by pack_reset() (at load and on a
## pack switch); the derived tables above are rebuilt by ensure().
static var _gw := 0
static var _gh := 0
static var _cpx := 0
static var _site: Array[int] = []
static var _port: Array[int] = []
# Water-extended steps for amphibious armies (2026-10-23): _wet marks the
# coastal sea cells (set by CFleet.ensure), _nbw / _nbcw the neighbour tables
# with the steps between land and those cells. Built on first use.
static var _wet := PackedByteArray()
static var _nbw := PackedInt32Array()
static var _nbcw := PackedInt32Array()
const WATER_STEP := 20   # the ridge cost (2026-10-27; was 10): wading is a last resort, a land path of flat/hill/woods is preferred
static var _camp: Array[int] = []

## The cell size (stage 1 of halving the cells, 2026-11-26; docs/design/campaign_rules.md "The cell size and what
## scales with it"). Every rule keeps its MAP distance: a quantity written in cells of the old size (OLD_CELL_PX map
## px) is m(n) = n * s() cells of this grid, an area in old cells m2(n) = n * s() * s(); the movement points a turn
## scale by s() and the per-cell step costs stay. s() is 1 while the grids are 20 px a cell.
const OLD_CELL_PX := 20
static var _s := 1
## Search heaps pack value * PACK + cell (ordered by value, then cell index) and the lane route cache keys a * PACK +
## b: 20 bits hold a grid of up to 1,048,575 cells (West at 10 px a cell: 88,736). The largest packed value is a
## search's g + h (under 2^34 even for a path that winds through every cell of that grid: _shortest's length * 4096)
## times PACK: under 2^54, far inside 63 bits.
const PACK_BITS := 20
const PACK := 1 << PACK_BITS
const PACK_MASK := PACK - 1


static func _static_init() -> void:
	pack_reset()


## The pack changed (CData.use_pack_script; also at load): read the active
## grid's sizes and drop every table built from the previous one.
static func pack_reset() -> void:
	var d := CData.GRID.get_script_constant_map()
	_gw = int(d["W"])
	_gh = int(d["H"])
	_cpx = int(d["CELL_PX"])
	if _cpx <= 0 or OLD_CELL_PX % _cpx != 0:
		push_error("CGrid: CELL_PX %d does not divide %d; the rules take the scale as 1" % [_cpx, OLD_CELL_PX])
		_s = 1
	else:
		_s = OLD_CELL_PX / _cpx
	if _gw * _gh >= PACK:
		push_error("CGrid: %d x %d cells do not fit the search packing (%d)" % [_gw, _gh, PACK])
	_site = d["SITE"]
	_port = d["PORT"]
	_camp = d["CAMP"]
	_n = 0
	_reg = PackedInt32Array()
	_mass = PackedInt32Array()
	_cost = PackedInt32Array()
	_nb = PackedInt32Array()
	_nbc = PackedInt32Array()
	_wet = PackedByteArray()
	_nbw = PackedInt32Array()
	_nbcw = PackedInt32Array()
	_links = {}
	_cells = []
	_terr = PackedInt32Array()
	_ovr = PackedByteArray()
	_road = PackedByteArray()
	_rmask = PackedInt32Array()
	_cross = {}
	_cross_list = []
	_fields = {}
	_hl = PackedByteArray()
	_nbc_max = 0
	_nbcw_max = 0
	_build_drop()
	_wbuild_drop()


static func ensure() -> void:
	if _n > 0:
		return
	while not build_step(INF):
		pass


# (2026-11-26, the warm-up in slices) ensure's build, a slice at a time (build_step): the same code as the one
# function it was, in phases, its locals kept here between the slices; nothing is handed to the tables above until
# the last phase, so a rule that runs between two slices calls ensure, which finishes the build, and sees the same
# tables as if it had been built at once.
static var _b_phase := 0  # 0 not started, 1 the rows, 2 the regions' cells and the crossings, 3 the steps, 4 hand over
static var _b_y := 0      # the next row of phases 1 and 3
static var _b_reg := PackedInt32Array()
static var _b_mass := PackedInt32Array()
static var _b_cost := PackedInt32Array()
static var _b_terr := PackedInt32Array()
static var _b_ovr := PackedByteArray()
static var _b_road := PackedByteArray()
static var _b_rmask := PackedInt32Array()
static var _b_counts := PackedInt32Array()
static var _b_nb := PackedInt32Array()
static var _b_nbc := PackedInt32Array()
static var _b_mx := 0
static var _b_cells: Array = []
static var _b_cross := {}
static var _b_cross_list: Array = []
## Cells a warm-up slice of ensure's build works through (the rows' parse; the steps cost about four times as much
## a cell and take a quarter): about 8 ms on the desktop of 2026-11-26.
const BUILD_CELLS := 60000


## One slice of ensure's build: about `cells` cells of a phase (whole rows; at least one), or the next short phase.
## True when the tables are built (by this call or before).
static func build_step(cells: int) -> bool:
	if _n > 0:
		return true
	var w := _gw
	var h := _gh
	var n := w * h
	if _b_phase == 0:
		_b_reg.resize(n)
		_b_mass.resize(n)
		_b_cost.resize(n)
		_b_terr.resize(n)
		_b_terr.fill(-1)
		_b_ovr.resize(n)
		_b_ovr.fill(0)
		_b_road.resize(n)
		_b_road.fill(0)
		_b_rmask.resize(n)
		_b_rmask.fill(0)
		_b_counts.resize(CData.region_count())
		_b_counts.fill(0)
		_b_y = 0
		_b_phase = 1
		return false
	var gd := CData.GRID.get_script_constant_map()
	var nreg := CData.region_count()
	if _b_phase == 1:
		# (2026-11-26, the 10 px grid made fast: the tables are built in local arrays, with each region's land, terrain
		# and cost read once, and handed to the statics at the end; the same values as before, cell by cell.)
		var reg := _b_reg
		var mass := _b_mass
		var cost_t := _b_cost
		var terr := _b_terr
		var ovr := _b_ovr
		var road := _b_road
		var counts := _b_counts
		_b_reg = PackedInt32Array()
		_b_mass = PackedInt32Array()
		_b_cost = PackedInt32Array()
		_b_terr = PackedInt32Array()
		_b_ovr = PackedByteArray()
		_b_road = PackedByteArray()
		_b_counts = PackedInt32Array()
		var r_land := PackedInt32Array()
		var r_terr := PackedInt32Array()
		var r_cost := PackedInt32Array()
		var r_woods := PackedInt32Array()
		for r in nreg:
			r_land.append(int(CData.REGIONS[r]["land"]))
			r_terr.append(int(CData.REGIONS[r]["terrain"]))
			r_cost.append(_region_cost(r))
			r_woods.append(CData.GRID_WOODS if int(CData.REGIONS[r]["forest"]) >= CData.WOODS_HEAVY else 0)
		var hill_cost := int(CData.GRID_COST[CData.HILL])
		var ridge_cost := int(CData.GRID_COST[CData.RIDGE])
		var road_cost: int = CData.GRID_ROAD
		var y0 := _b_y
		var y1 := mini(h, y0 + maxi(1, cells / maxi(w, 1)))
		for y in range(y0, y1):
			var row: PackedByteArray = (gd["ROWS"][y] as String).to_ascii_buffer()
			var trow: PackedByteArray = (gd["TERRAIN"][y] as String).to_ascii_buffer()
			var i0 := y * w
			for x in w:
				var i := i0 + x
				var ch := row[x]
				var r := -1
				if ch == 44:  # ","
					r = -2
				elif ch >= 65 and ch <= 90:
					r = ch - 65
				elif ch >= 97 and ch <= 122:
					r = ch - 97 + 26
				reg[i] = r
				if r < 0:
					mass[i] = -1
					cost_t[i] = 0
					continue
				mass[i] = r_land[r]
				var cc := r_cost[r]
				counts[r] += 1
				terr[i] = r_terr[r]
				# "." own terrain, "h" hill, "r" ridge; upper case also a road.
				var tc := trow[x]
				if tc == 104 or tc == 72:  # h H
					terr[i] = CData.HILL
					ovr[i] = 1
					cc = hill_cost + r_woods[r]
				elif tc == 114 or tc == 82:  # r R
					terr[i] = CData.RIDGE
					ovr[i] = 1
					cc = ridge_cost + r_woods[r]
				if tc == 61 or tc == 72 or tc == 82:  # = H R
					road[i] = 1
					cc = mini(cc, road_cost)
				cost_t[i] = cc
		_b_reg = reg
		_b_mass = mass
		_b_cost = cost_t
		_b_terr = terr
		_b_ovr = ovr
		_b_road = road
		_b_counts = counts
		_b_y = y1
		if y1 >= h:
			_b_phase = 2
		return false
	if _b_phase == 2:
		var reg := _b_reg
		var cost_t := _b_cost
		var rmask := _b_rmask
		var counts := _b_counts
		_b_cost = PackedInt32Array()
		_b_rmask = PackedInt32Array()
		# Each region's cells in index order: one flat array by region, sliced.
		var off := PackedInt32Array()
		off.resize(nreg + 1)
		for r in nreg:
			off[r + 1] = off[r] + counts[r]
		var flat := PackedInt32Array()
		flat.resize(off[nreg])
		var fill_at := off.duplicate()
		for i in n:
			var r := reg[i]
			if r >= 0:
				flat[fill_at[r]] = i
				fill_at[r] += 1
		_b_cells = []
		for r in nreg:
			_b_cells.append(flat.slice(off[r], off[r + 1]))
		for k in range(0, gd["OVERRIDES"].size(), 2):
			var c := int(gd["OVERRIDES"][k])
			if reg[c] >= 0:
				cost_t[c] = int(gd["OVERRIDES"][k + 1])
		for k in range(0, gd["RIVER"].size(), 2):
			rmask[int(gd["RIVER"][k])] = int(gd["RIVER"][k + 1])
		_b_cross = {}
		_b_cross_list = []
		for k in range(0, gd["CROSS"].size(), 4):
			var a := int(gd["CROSS"][k])
			var b := int(gd["CROSS"][k + 1])
			var id := int(gd["CROSS"][k + 2])
			_b_cross[a * n + b] = id
			_b_cross[b * n + a] = id
			while _b_cross_list.size() <= id:
				_b_cross_list.append([])
			_b_cross_list[id] = [a, b, int(gd["CROSS"][k + 3])]
		_b_cost = cost_t
		_b_rmask = rmask
		_b_nb.resize(n * 8)
		_b_nbc.resize(n * 8)
		_b_nb.fill(-1)
		_b_nbc.fill(0)
		_b_mx = 0
		_b_y = 0
		_b_phase = 3
		return false
	if _b_phase == 3:
		var reg := _b_reg
		var mass := _b_mass
		var cost_t := _b_cost
		var rmask := _b_rmask
		var nb := _b_nb
		var nbc := _b_nbc
		var cross := _b_cross
		var cross_list := _b_cross_list
		_b_nb = PackedInt32Array()
		_b_nbc = PackedInt32Array()
		var ford := m(CData.GRID_FORD)
		var mx := _b_mx
		var y0 := _b_y
		var y1 := mini(h, y0 + maxi(1, cells / 4 / maxi(w, 1)))
		for y in range(y0, y1):
			for x in w:
				var i := y * w + x
				if reg[i] < 0:
					continue
				var mi := mass[i]
				var rm := rmask[i]
				var i8 := i * 8
				for k in 8:
					var nx := x + DX[k]
					var ny := y + DY[k]
					if nx < 0 or ny < 0 or nx >= w or ny >= h:
						continue
					var j := ny * w + nx
					if reg[j] < 0 or mass[j] != mi:
						continue
					var extra := 0
					if rm & (1 << k) != 0:
						# A river: only at a crossing (never a diagonal).
						var cid := int(cross.get(i * n + j, -1))
						if cid < 0 or k % 2 == 1:
							continue
						if int(cross_list[cid][2]) == CData.CROSS_FORD:
							extra = ford  # (U4, 2026-11-26: paid once per crossing, so it keeps its share of a turn)
					var sc := 0
					if k % 2 == 1:
						var oa := y * w + nx
						var ob := ny * w + x
						if not ((reg[oa] >= 0 and mass[oa] == mi) or (reg[ob] >= 0 and mass[ob] == mi)):
							continue
						sc = cost_t[j] * 14 / 10
					else:
						sc = cost_t[j] + extra
					nbc[i8 + k] = sc
					nb[i8 + k] = j
					if sc > mx:
						mx = sc
		_b_nb = nb
		_b_nbc = nbc
		_b_mx = mx
		_b_y = y1
		if y1 >= h:
			_b_phase = 4
		return false
	# Phase 4: hand the tables over, as the one function did at its end.
	_cells = _b_cells
	_cross = _b_cross
	_cross_list = _b_cross_list
	_reg = _b_reg
	_mass = _b_mass
	_cost = _b_cost
	_terr = _b_terr
	_ovr = _b_ovr
	_road = _b_road
	_rmask = _b_rmask
	_nb = _b_nb
	_nbc = _b_nbc
	_nbc_max = _b_mx
	_build_drop()
	_hl = PackedByteArray()
	_hl.resize(n)
	# A pack with ships (CData.ships_on) has no sea lanes for armies: they
	# cross on fleets (campaign/cfleet.gd).
	# (R2: the Rome pack keeps them, its SHIPS constant LANES_FOR_ARMIES.)
	var lanes_armies := not CData.ships_on() or int(CData.ship_const("LANES_FOR_ARMIES", 0)) != 0
	for pair in (CData.SEA_LANES if lanes_armies else []):
		var a := CData.region_index(pair[0])
		var b := CData.region_index(pair[1])
		_link(port(a), port(b), b)
		_link(port(b), port(a), a)
	_n = n
	return true


## Drops ensure's build in progress (a pack change) or its scratch once handed over.
static func _build_drop() -> void:
	_b_phase = 0
	_b_y = 0
	_b_reg = PackedInt32Array()
	_b_mass = PackedInt32Array()
	_b_cost = PackedInt32Array()
	_b_terr = PackedInt32Array()
	_b_ovr = PackedByteArray()
	_b_road = PackedByteArray()
	_b_rmask = PackedInt32Array()
	_b_counts = PackedInt32Array()
	_b_nb = PackedInt32Array()
	_b_nbc = PackedInt32Array()
	_b_mx = 0
	_b_cells = []
	_b_cross = {}
	_b_cross_list = []


static func _region_cost(r: int) -> int:
	var c := int(CData.GRID_COST.get(int(CData.REGIONS[r]["terrain"]), 10))
	if int(CData.REGIONS[r]["forest"]) >= CData.WOODS_HEAVY:
		c += CData.GRID_WOODS
	return c


static func _link(a: int, b: int, rb: int) -> void:
	if not _links.has(a):
		_links[a] = []
	(_links[a] as Array).append([b, rb])
	_hl[a] = 1


# --------------------------------------------------------------- lookups ---

static func width() -> int:
	return _gw


static func height() -> int:
	return _gh


static func count() -> int:
	ensure()
	return _n


static func cell_px() -> int:
	return _cpx


## The scale: old cells (OLD_CELL_PX map px) per cell of this grid's side (1 today, 2 at 10 px a cell).
static func s() -> int:
	return _s


## n old cells of map distance (a radius, a range, movement points) in this grid's cells.
static func m(n: int) -> int:
	return n * _s


## An area of n old cells (a cell-count cap, a search's node cap) in this grid's cells.
static func m2(n: int) -> int:
	return n * _s * _s


## The cell at old-cell coordinates (ox, oy) (a coordinate written for 20 px cells: data, scenarios, tests): the
## corner cell (ox * s, oy * s) of the s x s block that the old cell covers (-1 outside the grid).
static func at_old(ox: int, oy: int) -> int:
	return at(ox * _s, oy * _s)


static func cx(c: int) -> int:
	return c % _gw


static func cy(c: int) -> int:
	return c / _gw


## Cell at (x, y), -1 outside the grid.
static func at(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= _gw or y >= _gh:
		return -1
	return y * _gw + x


## Region of cell c (-1 sea, -2 unclaimed land).
static func region(c: int) -> int:
	ensure()
	return _reg[c] if c >= 0 and c < _n else -1


static func passable(c: int) -> bool:
	ensure()
	return c >= 0 and c < _n and _reg[c] >= 0


static func cost(c: int) -> int:
	ensure()
	return _cost[c]


## Terrain kind of cell c (a sim/terrain.gd kind: the region's own, or the
## grid's hill / ridge override), -1 for the sea and unclaimed land.
static func cell_terrain(c: int) -> int:
	ensure()
	return _terr[c] if c >= 0 and c < _n else -1


## The grid's hill / ridge override of cell c (a terrain kind), -1 none.
static func terrain_override(c: int) -> int:
	ensure()
	return _terr[c] if c >= 0 and c < _n and _ovr[c] != 0 else -1


static func is_road(c: int) -> bool:
	ensure()
	return c >= 0 and c < _n and _road[c] != 0


## River mask of cell c: bit k set when the step in direction k (N, NE, E,
## SE, S, SW, W, NW) crosses a river (crossing or not).
static func river_mask(c: int) -> int:
	ensure()
	return _rmask[c] if c >= 0 and c < _n else 0


## The crossing whose step joins cells a and b (either way round), -1 none.
static func crossing_at(a: int, b: int) -> int:
	ensure()
	if a < 0 or b < 0 or a >= _n or b >= _n:
		return -1
	return int(_cross.get(a * _n + b, -1))


static func crossing_count() -> int:
	ensure()
	return _cross_list.size()


## Crossing id's [cell a, cell b, kind (CData.CROSS_FORD / CROSS_BRIDGE)].
static func crossing(id: int) -> Array:
	ensure()
	return _cross_list[id]


## Crossings with a step from cell c: [[id, other cell], ...] (id order).
static func crossings_from(c: int) -> Array:
	ensure()
	var out: Array = []
	if c < 0 or c >= _n or _rmask[c] == 0:
		return out
	for id in _cross_list.size():
		var cr: Array = _cross_list[id]
		if int(cr[0]) == c:
			out.append([id, int(cr[1])])
		elif int(cr[1]) == c:
			out.append([id, int(cr[0])])
	return out


static func site(r: int) -> int:
	return _site[r]


static func port(r: int) -> int:
	return _port[r]


static func camp(r: int) -> int:
	return _camp[r]


## The region of every cell (as region(c), index order; read only): for the builders that walk the whole grid.
static func region_table() -> PackedInt32Array:
	ensure()
	return _reg


## Region r's cells (index order).
static func cells_of(r: int) -> PackedInt32Array:
	ensure()
	return _cells[r]


## Sea lane destinations from cell c: [[cell, region], ...] (only port cells).
static func links(c: int) -> Array:
	ensure()
	return _links.get(c, [])


## The settlement region whose cell c is, else -1.
static func site_region(c: int) -> int:
	var r := region(c)
	if r >= 0 and site(r) == c:
		return r
	return -1


## Chebyshev distance (0 the same cell, 1 next to it: "the ring").
static func cheb(a: int, b: int) -> int:
	return maxi(absi(a % _gw - b % _gw), absi(a / _gw - b / _gw))


static func d2(a: int, b: int) -> int:
	var dx := a % _gw - b % _gw
	var dy := a / _gw - b / _gw
	return dx * dx + dy * dy


## Cell b lies within the circle of radius rad around a (dx^2 + dy^2 <=
## rad^2 + rad: radius 2 is the 5 x 5 square without its corners).
static func within(a: int, b: int, rad: int) -> bool:
	return d2(a, b) <= rad * rad + rad


## Cells within radius rad of c (index order, passable or not, on the grid).
static func disc(c: int, rad: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x0 := c % _gw
	var y0 := c / _gw
	for dy in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			if dx * dx + dy * dy > rad * rad + rad:
				continue
			var j := at(x0 + dx, y0 + dy)
			if j >= 0:
				out.append(j)
	return out  # (rows top to bottom, each left to right: already in index order)


## A radius in OLD cells (the rules' radii: zones of control, support, a fleet's zone): the same map circle at any
## scale (dx^2 + dy^2 <= lim_m(rad); with s = 1 exactly within() and disc()). Scaling the radius instead
## (within(a, b, rad * s)) gives s^2 rad^2 + s rad, a smaller circle (radius 2: 20 against 24 at s = 2).
static func within_m(a: int, b: int, rad: int) -> bool:
	return d2(a, b) <= lim_m(rad)


## The squared distance (this grid's cells) a radius rad in OLD cells reaches: s^2 (rad^2 + rad) + s^2 - 1. At s = 1
## the old disc; at s = 2 the cells whose centres lie in it cover the old disc's area within 9 % for every radius 1
## to 8 (2026-11-26, the switch to 10 px: s^2 (rad^2 + rad) alone was 31 % short at radius 1 and 18 % at 2, the
## old cells' corners beyond the circle; tests/grid_scale_probe.gd's zone areas).
static func lim_m(rad: int) -> int:
	return (rad * rad + rad + 1) * _s * _s - 1


## The drawn radius in this grid's cells of a disc_m of radius rad (old cells), out to its cells' outer edge.
static func radius_m(rad: int) -> float:
	return sqrt(float(lim_m(rad))) + 0.5


static func disc_m(c: int, rad: int) -> PackedInt32Array:
	if _s == 1:
		return disc(c, rad)
	var out := PackedInt32Array()
	var x0 := c % _gw
	var y0 := c / _gw
	var lim := lim_m(rad)
	var r := int(sqrt(float(lim)))
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy > lim:
				continue
			var j := at(x0 + dx, y0 + dy)
			if j >= 0:
				out.append(j)
	return out


## The ring and contact distance (one old cell of map distance, Chebyshev): b is on a's ring, beside it, "together"
## with it (cheb(a, b) <= s(); with s = 1 the eight neighbours and the cell itself).
static func near(a: int, b: int) -> bool:
	return cheb(a, b) <= _s


## (2026-11-26) Contact: cells a and b touch, the 20 px rule "within one old cell" (the 8 neighbours at 20 px) at any
## cell size, as a disc: 2 (dx^2 + dy^2) <= 5 s^2. At s = 1 exactly cheb <= 1; at s = 2 the 37 cells with
## dx^2 + dy^2 <= 10 (3700 px^2 against the old 3 x 3 block's 3600; the square cheb <= 2 had 2500).
static func touch(a: int, b: int) -> bool:
	var dx := a % _gw - b % _gw
	var dy := a / _gw - b / _gw
	return 2 * (dx * dx + dy * dy) <= 5 * _s * _s


## The cells that touch c (touch(), c itself included; on the grid; index order).
static func touch_cells(c: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x0 := c % _gw
	var y0 := c / _gw
	var r := 2 * _s - 1  # (the disc's half width: 1 at s = 1, 3 at s = 2)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var j := at(x0 + dx, y0 + dy)
			if j >= 0 and touch_d(dx, dy):
				out.append(j)
	return out


## touch() for a cell offset (dx, dy).
static func touch_d(dx: int, dy: int) -> bool:
	return 2 * (dx * dx + dy * dy) <= 5 * _s * _s


## The cells within Chebyshev radius rad of c (this grid's cells; index order): the ring as a square. ring_cells(c)
## is square(c, s()); with s = 1 the same cells as disc(c, 1).
static func square(c: int, rad: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x0 := c % _gw
	var y0 := c / _gw
	for dy in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var j := at(x0 + dx, y0 + dy)
			if j >= 0:
				out.append(j)
	return out


static func ring_cells(c: int) -> PackedInt32Array:
	return square(c, _s)


## Octile distance in tenths of a straight step (10 straight, 14 diagonal).
static func octile(a: int, b: int) -> int:
	var dx := absi(a % _gw - b % _gw)
	var dy := absi(a / _gw - b / _gw)
	return 10 * maxi(dx, dy) + 4 * mini(dx, dy)


## Compass sector (0 N, 1 NE ... 7 NW) of cell `from` seen from cell `at_c`
## (north is up on the map), -1 for the same cell.
static func sector(at_c: int, from: int) -> int:
	var dx := from % _gw - at_c % _gw
	var dy := at_c / _gw - from / _gw  # north positive
	if dx == 0 and dy == 0:
		return -1
	var ax := absi(dx)
	var ay := absi(dy)
	if ay * 1000 >= ax * 2414:
		return 0 if dy > 0 else 4
	if ax * 1000 >= ay * 2414:
		return 2 if dx > 0 else 6
	if dx > 0:
		return 1 if dy > 0 else 3
	return 7 if dy > 0 else 5


## Step cost from cell a to its neighbour b (0 if not a step).
static func step_cost(a: int, b: int) -> int:
	ensure()
	for k in 8:
		if _nb[a * 8 + k] == b:
			return _nbc[a * 8 + k]
	return 0


## CFleet.ensure hands over the coastal sea cells (1 = an open-sea cell within
## one cell of land) the amphibious armies may paddle on.
static func set_wet(mask: PackedByteArray) -> void:
	_wet = mask
	_nbw = PackedInt32Array()
	_nbcw = PackedInt32Array()
	_wbuild_drop()


## Cell c is coastal water an amphibious army may stand on.
static func is_wet(c: int) -> bool:
	return c >= 0 and c < _wet.size() and _wet[c] != 0


## The neighbour tables with the water steps (the land ones plus every step
## between a land cell and a wet cell, or two wet cells: WATER_STEP a straight
## step, a diagonal x 14 / 10; a landing costs the land cell's own cost).
## Without wet cells (a pack with no ships) the land tables.
static func _water_tables() -> void:
	ensure()
	while not water_step(INF):
		pass


# (2026-11-26, the warm-up in slices) _water_tables' build a slice at a time (water_step): the same loop, its tables
# kept here until the last cell and handed over then (a search between two slices calls _water_tables, which ends it).
static var _wb_i := -1   # the next cell; -1 not started
static var _wb_nb := PackedInt32Array()
static var _wb_nbc := PackedInt32Array()
static var _wb_max := 0


## One slice of the water tables' build (about `cells` cells; the grid's tables are built first, whole). True when
## there is nothing to build: the tables exist, or no wet cells are set (as _water_tables, which then leaves them
## empty).
static func water_step(cells: int) -> bool:
	ensure()
	if not _nbw.is_empty() or _wet.size() != _n:
		return true
	if _wb_i < 0:
		_wb_nb = _nb.duplicate()
		_wb_nbc = _nbc.duplicate()
		_wb_max = _nbc_max
		_wb_i = 0
		return false
	var w := _gw
	var nbw := _wb_nb
	var nbcw := _wb_nbc
	_wb_nb = PackedInt32Array()
	_wb_nbc = PackedInt32Array()
	var mx := _wb_max
	var i1 := mini(_n, _wb_i + maxi(1, cells))
	for i in range(_wb_i, i1):
		var iw := _wet[i] != 0
		if not iw and _reg[i] < 0:
			continue
		var x := i % w
		var y := i / w
		for k in 8:
			var nx := x + DX[k]
			var ny := y + DY[k]
			if nx < 0 or ny < 0 or nx >= w or ny >= _gh:
				continue
			var j := ny * w + nx
			var jw := _wet[j] != 0
			if not iw and not jw:
				continue
			if not jw and _reg[j] < 0:
				continue
			if k % 2 == 1:
				var oa := y * w + nx
				var ob := ny * w + x
				if _wet[oa] == 0 and _wet[ob] == 0:
					continue
			var base := WATER_STEP if jw else _cost[j]
			nbw[i * 8 + k] = j
			nbcw[i * 8 + k] = base * 14 / 10 if k % 2 == 1 else base
			mx = maxi(mx, nbcw[i * 8 + k])
	_wb_i = i1
	if i1 < _n:
		_wb_nb = nbw
		_wb_nbc = nbcw
		_wb_max = mx
		return false
	_nbw = nbw
	_nbcw = nbcw
	_nbcw_max = mx
	_wbuild_drop()
	return true


## The water steps are still to build (wet cells set, the tables not yet handed over).
static func water_pending() -> bool:
	ensure()
	return _nbw.is_empty() and _wet.size() == _n


## Drops the water tables' build in progress (new wet cells, a pack change) or its scratch once handed over.
static func _wbuild_drop() -> void:
	_wb_i = -1
	_wb_nb = PackedInt32Array()
	_wb_nbc = PackedInt32Array()
	_wb_max = 0


## True when the water tables exist (a pack with ships).
static func has_water() -> bool:
	_water_tables()
	return not _nbw.is_empty()


## Step cost from a to its neighbour b with the water steps (0 if not a step).
static func step_cost_w(a: int, b: int) -> int:
	_water_tables()
	if _nbw.is_empty():
		return step_cost(a, b)
	for k in 8:
		if _nbw[a * 8 + k] == b:
			return _nbcw[a * 8 + k]
	return 0


# --------------------------------------------------------------- searches ---

## Cheapest path for an army with `full` points a turn and `mp` left now
## from `start` to `goal` (adjacent: stop on the first cell next to goal,
## the ring of a settlement or an army). block: PackedByteArray (1 = may not
## enter; the goal itself is never entered when adjacent), or empty; zone:
## PackedInt32Array (> 0 = may not enter either: zones of control), or empty. A* on
## g = turn * full + (full - points left) with the octile heuristic, ties by
## cell index; sea lanes from port cells (full points, all used). Returns
## {"path": [cells after start], "t": [turn each is reached], "m": [points
## left there]} or {} (no path within max_turns or max_nodes expansions).
static func find_path(start: int, goal: int, full: int, mp: int, block: PackedByteArray,
		zone: PackedInt32Array = PackedInt32Array(), adjacent: bool = false, max_turns: int = 12,
		max_nodes: int = -1, water: bool = false) -> Dictionary:
	if max_nodes < 0:
		max_nodes = m2(6000)  # (a node cap is an area of old cells: callers pass theirs through m2())
	var res := _find_cheapest(start, goal, full, mp, block, zone, adjacent, max_turns, max_nodes, water)
	if water or not detour_rule or res.is_empty() or (res["path"] as Array).size() < 3:
		return res
	return _limit_detour(res, start, goal, full, mp, block, zone, adjacent, max_nodes)


## The cheapest path (A* on the g above), whatever its shape.
static func _find_cheapest(start: int, goal: int, full: int, mp: int, block: PackedByteArray,
		zone: PackedInt32Array, adjacent: bool, max_turns: int, max_nodes: int, water: bool = false) -> Dictionary:
	ensure()
	if water:
		_water_tables()
		water = not _nbw.is_empty()
	if start < 0 or goal < 0 or full <= 0:
		return {}
	if (adjacent and near(start, goal)) or (not adjacent and start == goal):
		return {"path": [], "t": [], "m": []}
	var n := _n
	var w := _gw
	var nb := _nbw if water else _nb
	var nbc := _nbcw if water else _nbc
	var g := PackedInt32Array()
	g.resize(n)
	g.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var hv := PackedInt32Array()  # heuristic per cell (-1: not yet)
	hv.resize(n)
	hv.fill(-1)
	var has_block := block.size() == n
	var has_zone := zone.size() == n
	var gx := goal % w
	var gy := goal / w
	var m0 := clampi(mp, 0, full)
	g[start] = full - m0
	hv[start] = _h(start, gx, gy, w)
	# The open list (2026-11-26, the 10 px grid made fast; was a binary heap of value * PACK + cell): buckets by value
	# (g + h, a small integer). It hands out the entries in exactly the heap's order, (value, cell) ascending. The
	# bucket being taken, cur, is `act`: its entries as -cell, sorted, so that the smallest cell is last; an entry of
	# that value is inserted in its place. The other buckets are lists linked through packed arrays (head per value,
	# cel / nxt per entry); a bucket is moved into `act` and sorted when it is reached. Every bucket below cur is
	# empty, so an entry of a smaller value (the heuristic is not consistent) becomes the bucket taken next, and the
	# entries left in `act` go back to their list.
	var cur := g[start] + hv[start]
	var hsz := maxi(cur + 1, 64) * 2
	var head := PackedInt32Array()
	head.resize(hsz)
	head.fill(-1)
	var pcap := 4096
	var cel := PackedInt32Array()
	var nxt := PackedInt32Array()
	cel.resize(pcap)
	nxt.resize(pcap)
	var np := 0
	var act := PackedInt32Array([-start])
	var qn := 1
	var hl := _hl
	var found := -1
	var nodes := 0
	var cap := max_turns * full + full
	var s1 := _s
	while qn > 0:
		var an := act.size()
		if an == 0:
			cur += 1
			while head[cur] < 0:
				cur += 1
			var e := head[cur]
			head[cur] = -1
			while e >= 0:
				act.append(-cel[e])
				e = nxt[e]
			act.sort()
			an = act.size()
		var u := -act[an - 1]
		act.resize(an - 1)
		qn -= 1
		var gu := g[u]
		if cur != gu + hv[u]:
			continue  # stale entry
		var ux := u % w
		var uy := u / w
		if adjacent:
			if absi(ux - gx) <= s1 and absi(uy - gy) <= s1:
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
			# Exactly out of points at the end of turn t - 1: same as turn t
			# with nothing left.
			t = gu / full - 1
			left = 0
		var base := u * 8
		for k in 8:
			var v := nb[base + k]
			if v < 0:
				continue
			var c := nbc[base + k]
			var ng := gu + c if left >= c else (t + 1) * full + c
			# (a blocked cell, one in a zone and the goal when adjacent are never entered, so their g stays INF: testing
			# them after the cheaper value test gives the same steps)
			if ng >= g[v] or (has_block and block[v] != 0) or (has_zone and zone[v] > 0) or (adjacent and v == goal):
				continue
			g[v] = ng
			prev[v] = u
			if hv[v] < 0:
				var dx := absi(v % w - gx)
				var dy := absi(v / w - gy)
				hv[v] = (10 * maxi(dx, dy) + 4 * mini(dx, dy)) * H_PCT / 100
			var f := ng + hv[v]
			if f > cur:
				if f >= hsz:
					var old := hsz
					hsz = f * 2
					head.resize(hsz)
					for i in range(old, hsz):
						head[i] = -1
				if np == pcap:
					pcap *= 2
					cel.resize(pcap)
					nxt.resize(pcap)
				cel[np] = v
				nxt[np] = head[f]
				head[f] = np
				np += 1
			elif f == cur:
				act.insert(act.bsearch(-v), -v)
			else:
				# Below the bucket being taken (the heuristic is not consistent): put that bucket's entries back in its list
				# (it is sorted again when it is reached) and take this one next.
				for x in act:
					if np == pcap:
						pcap *= 2
						cel.resize(pcap)
						nxt.resize(pcap)
					cel[np] = -x
					nxt[np] = head[cur]
					head[cur] = np
					np += 1
				act.resize(1)
				act[0] = -v
				cur = f
			qn += 1
		if hl[u] != 0:
			for ln in _links[u]:
				var v2 := int(ln[0])
				if (has_block and block[v2] != 0) or (has_zone and zone[v2] > 0):
					continue
				var ng2 := t * full + full if left == full else (t + 1) * full + full
				if ng2 < g[v2]:
					g[v2] = ng2
					prev[v2] = u
					if hv[v2] < 0:
						hv[v2] = _h(v2, gx, gy, w)
					var f2 := ng2 + hv[v2]
					if f2 > cur:
						if f2 >= hsz:
							var old := hsz
							hsz = f2 * 2
							head.resize(hsz)
							for i in range(old, hsz):
								head[i] = -1
						if np == pcap:
							pcap *= 2
							cel.resize(pcap)
							nxt.resize(pcap)
						cel[np] = v2
						nxt[np] = head[f2]
						head[f2] = np
						np += 1
					elif f2 == cur:
						act.insert(act.bsearch(-v2), -v2)
					else:
						# Below the bucket being taken (the heuristic is not consistent): put that bucket's entries back in its list
						# (it is sorted again when it is reached) and take this one next.
						for x in act:
							if np == pcap:
								pcap *= 2
								cel.resize(pcap)
								nxt.resize(pcap)
							cel[np] = -x
							nxt[np] = head[cur]
							head[cur] = np
							np += 1
						act.resize(1)
						act[0] = -v2
						cur = f2
					qn += 1
	last_nodes = nodes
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


## The detour rule (owner 2026-10-22: an army went east through Veracruz to
## reach Orizaba to its west). The cheapest path is taken only when it is at
## most DETOUR_PCT % longer than the direct path (the fewest cells, as octile
## length: 10 a straight step, 14 a diagonal; ties by the cheaper) or when it
## arrives a whole turn sooner than the direct path; otherwise the army walks
## the direct path. So the turn of arrival never gets later. Paths that use a
## sea link are left alone. (static var: the tests measure with and without.)
const DETOUR_PCT := 25
static var detour_rule := true


static func _path_len(start: int, path: Array) -> int:
	var tot := 0
	var prev := start
	for c in path:
		tot += 10 if (prev % _gw == int(c) % _gw or prev / _gw == int(c) / _gw) else 14
		prev = int(c)
	return tot


static func _limit_detour(res: Dictionary, start: int, goal: int, full: int, mp: int,
		block: PackedByteArray, zone: PackedInt32Array, adjacent: bool, max_nodes: int) -> Dictionary:
	var path: Array = res["path"]
	var prev := start
	for c in path:
		if cheb(prev, int(c)) != 1:
			return res  # a sea link: not a walk
		prev = int(c)
	var plen := _path_len(start, path)
	var lb := octile(start, goal) - (14 * _s if adjacent else 0)
	if plen * 100 <= maxi(lb, 0) * (100 + DETOUR_PCT):
		return res  # within the bound of any direct path
	var direct := _shortest(start, goal, block, zone, adjacent, max_nodes * 2)
	if direct.is_empty():
		return res
	var dlen := _path_len(start, direct)
	if plen * 100 <= dlen * (100 + DETOUR_PCT):
		return res
	var sched := _schedule(direct, start, full, mp)
	var t_det: int = (res["t"] as Array)[(res["t"] as Array).size() - 1]
	var t_dir: int = (sched["t"] as Array)[(sched["t"] as Array).size() - 1]
	if t_det < t_dir:
		return res  # the detour saves a whole turn
	return sched


## The turn and the points left at each cell of a walked path (find_path's
## "t" and "m"), by the same rule as the search.
static func _schedule(path: Array, start: int, full: int, mp: int) -> Dictionary:
	var ts: Array = []
	var ms: Array = []
	var gu := full - clampi(mp, 0, full)
	var prev := start
	for c in path:
		var t := gu / full
		var left := full - (gu - t * full)
		if gu > 0 and gu % full == 0:
			t = gu / full - 1
			left = 0
		var cst := step_cost(prev, int(c))
		gu = gu + cst if left >= cst else (t + 1) * full + cst
		var tt := gu / full
		var lf := full - (gu - tt * full)
		if gu > 0 and gu % full == 0:
			tt -= 1
			lf = 0
		ts.append(tt)
		ms.append(lf)
		prev = int(c)
	return {"path": path, "t": ts, "m": ms}


## The direct path: the fewest octile length, ties by the cheaper step costs
## (A* on length * 4096 + cost). Walking steps only; {} none within max_nodes.
static func _shortest(start: int, goal: int, block: PackedByteArray, zone: PackedInt32Array,
		adjacent: bool, max_nodes: int) -> Array:
	var n := _n
	var w := _gw
	var g := PackedInt32Array()
	g.resize(n)
	g.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var has_block := block.size() == n
	var has_zone := zone.size() == n
	var gx := goal % w
	var gy := goal / w
	g[start] = 0
	var heap: Array[int] = []
	_push(heap, octile(start, goal) * 4096 * PACK + start)
	var found := -1
	var nodes := 0
	while not heap.is_empty():
		var top := _pop(heap)
		var u := top & PACK_MASK
		var gu := g[u]
		var hu := octile(u, goal) * 4096
		if top >> PACK_BITS != gu + hu:
			continue
		if adjacent:
			if absi(u % w - gx) <= _s and absi(u / w - gy) <= _s:
				found = u
				break
		elif u == goal:
			found = u
			break
		nodes += 1
		if nodes > max_nodes:
			break
		var base := u * 8
		for k in 8:
			var v := _nb[base + k]
			if v < 0 or (has_block and block[v] != 0) or (has_zone and zone[v] > 0):
				continue
			if adjacent and v == goal:
				continue
			var ng := gu + (10 if k % 2 == 0 else 14) * 4096 + _nbc[base + k]
			if ng < g[v]:
				g[v] = ng
				prev[v] = u
				_push(heap, (ng + octile(v, goal) * 4096) * PACK + v)
	if found < 0:
		return []
	var path: Array = []
	var c2 := found
	while c2 != start:
		path.push_front(c2)
		c2 = prev[c2]
	return path


## The search's heuristic: the octile distance at H_PCT % of the cheapest
## step (a little greedy: fewer cells searched for a path within a few
## points of the cheapest; deterministic all the same). 130 since the 10 px
## grid (2026-11-26; 150 before): a path crosses twice the cells, and at 150
## the search missed roads the 20 px search found (Tabasco and Campeche to
## Tayasal walked the forest beside the Camino de Campeche, a turn later).
## At 130 the share of paths more than 5 % dearer than the cheapest is below
## the 20 px game's on both packs (tests/path_quality_probe.gd).
const H_PCT := 130


static func _h(c: int, gx: int, gy: int, w: int) -> int:
	var dx := absi(c % w - gx)
	var dy := absi(c / w - gy)
	return (10 * maxi(dx, dy) + 4 * mini(dx, dy)) * H_PCT / 100


## Every cell an army reaches (Dijkstra on the same g as find_path) up to
## turn max_t: PackedInt32Array per cell, the turn it gets there (-1 never;
## 0 this turn). Cells marked in block are not entered; cells with stop > 0
## (PackedInt32Array, may be empty) are entered but not left (a zone of
## control).
static func reach(start: int, full: int, mp: int, block: PackedByteArray, max_t: int = 0,
		stop: PackedInt32Array = PackedInt32Array(), water: bool = false) -> PackedInt32Array:
	ensure()
	var nbr := _nb
	var nbcr := _nbc
	if water:
		_water_tables()
		if not _nbw.is_empty():
			nbr = _nbw
			nbcr = _nbcw
	var out := PackedInt32Array()
	out.resize(_n)
	out.fill(-1)
	if start < 0 or full <= 0:
		return out
	var g := PackedInt32Array()
	g.resize(_n)
	g.fill(INF)
	var has_block := block.size() == _n
	var has_stop := stop.size() == _n
	g[start] = full - clampi(mp, 0, full)
	var heap: Array[int] = [g[start] * PACK + start]
	var cap := (max_t + 1) * full
	while not heap.is_empty():
		var top := _pop(heap)
		var u := top & PACK_MASK
		var gu := g[u]
		if top >> PACK_BITS != gu:
			continue
		var t := gu / full
		var left := full - (gu - t * full)
		if gu > 0 and gu % full == 0:
			t -= 1
			left = 0
		out[u] = t
		if has_stop and stop[u] > 0 and u != start:
			continue
		for k in 8:
			var v := nbr[u * 8 + k]
			if v < 0 or (has_block and block[v] != 0):
				continue
			var c := nbcr[u * 8 + k]
			var ng := gu + c if left >= c else (t + 1) * full + c
			if ng <= cap and ng < g[v]:
				g[v] = ng
				_push(heap, ng * PACK + v)
		if _links.has(u):
			for ln in _links[u]:
				var v2 := int(ln[0])
				if has_block and block[v2] != 0:
					continue
				var ng2 := t * full + full if left == full else (t + 1) * full + full
				if ng2 <= cap and ng2 < g[v2]:
					g[v2] = ng2
					_push(heap, ng2 * PACK + v2)
	return out


## Static distance field from cell `src` (points over passable land, a sea
## lane costing `sea` points; no state: peace, armies and battles ignored).
## Memoised per (src, sea): the same on every client. water: over the
## amphibious armies' tables too (the coastal sea cells, _water_tables, which
## CFleet.ensure enables; without them the land field), memoised apart.
static func field(src: int, sea: int, water: bool = false) -> PackedInt32Array:
	ensure()
	var key := src * PACK + sea
	var nb := _nb
	var nbc := _nbc
	if water:
		_water_tables()
		if _nbw.is_empty():
			return field(src, sea)  # (no water tables yet: never memoised as water)
		key = -1 - key
		nb = _nbw
		nbc = _nbcw
	if _fields.has(key):
		return _fields[key]
	var top := _nbcw_max if water else _nbc_max
	var g := PackedInt32Array()
	g.resize(_n)
	g.fill(INF)
	g[src] = 0
	# A bucket queue (costs are small integers) on a ring of 2^k buckets: every value pending lies within the largest
	# step (a sea lane's included) of the one being taken, so a bucket holds one value. Each bucket is a list linked
	# through packed arrays (no Dictionary, no Array per value). The field is Dijkstra's: its values do not depend on
	# the order the cells of one value are taken in. (2026-11-26, the 10 px grid made fast: was a Dictionary of
	# Arrays; the same values.)
	var size := 1
	while size <= maxi(top, sea):
		size <<= 1
	var mask := size - 1
	var head := PackedInt32Array()
	head.resize(size)
	head.fill(-1)
	var cap := _n + (_n >> 1)
	var cel := PackedInt32Array()
	var nxt := PackedInt32Array()
	cel.resize(cap)
	nxt.resize(cap)
	cel[0] = src
	nxt[0] = -1
	head[0] = 0
	var np := 1
	var pending := 1
	var cur := 0
	var hl := _hl
	while pending > 0:
		# Take bucket cur's whole list (a step costs at least 1: nothing joins it meanwhile).
		var hb := cur & mask
		var e := head[hb]
		head[hb] = -1
		while e >= 0:
			var u := cel[e]
			e = nxt[e]
			pending -= 1
			if g[u] != cur:
				continue
			# The eight neighbours, unrolled (the loop's own steps were a tenth of the time).
			var base: int = u * 8
			var v := 0
			var ng := 0
			v = nb[base]
			if v >= 0:
				ng = cur + nbc[base]
				if ng < g[v]:
					g[v] = ng
					if np == cap:
						cap += cap >> 1
						cel.resize(cap)
						nxt.resize(cap)
					cel[np] = v
					nxt[np] = head[ng & mask]
					head[ng & mask] = np
					np += 1
					pending += 1
			v = nb[base + 1]
			if v >= 0:
				ng = cur + nbc[base + 1]
				if ng < g[v]:
					g[v] = ng
					if np == cap:
						cap += cap >> 1
						cel.resize(cap)
						nxt.resize(cap)
					cel[np] = v
					nxt[np] = head[ng & mask]
					head[ng & mask] = np
					np += 1
					pending += 1
			v = nb[base + 2]
			if v >= 0:
				ng = cur + nbc[base + 2]
				if ng < g[v]:
					g[v] = ng
					if np == cap:
						cap += cap >> 1
						cel.resize(cap)
						nxt.resize(cap)
					cel[np] = v
					nxt[np] = head[ng & mask]
					head[ng & mask] = np
					np += 1
					pending += 1
			v = nb[base + 3]
			if v >= 0:
				ng = cur + nbc[base + 3]
				if ng < g[v]:
					g[v] = ng
					if np == cap:
						cap += cap >> 1
						cel.resize(cap)
						nxt.resize(cap)
					cel[np] = v
					nxt[np] = head[ng & mask]
					head[ng & mask] = np
					np += 1
					pending += 1
			v = nb[base + 4]
			if v >= 0:
				ng = cur + nbc[base + 4]
				if ng < g[v]:
					g[v] = ng
					if np == cap:
						cap += cap >> 1
						cel.resize(cap)
						nxt.resize(cap)
					cel[np] = v
					nxt[np] = head[ng & mask]
					head[ng & mask] = np
					np += 1
					pending += 1
			v = nb[base + 5]
			if v >= 0:
				ng = cur + nbc[base + 5]
				if ng < g[v]:
					g[v] = ng
					if np == cap:
						cap += cap >> 1
						cel.resize(cap)
						nxt.resize(cap)
					cel[np] = v
					nxt[np] = head[ng & mask]
					head[ng & mask] = np
					np += 1
					pending += 1
			v = nb[base + 6]
			if v >= 0:
				ng = cur + nbc[base + 6]
				if ng < g[v]:
					g[v] = ng
					if np == cap:
						cap += cap >> 1
						cel.resize(cap)
						nxt.resize(cap)
					cel[np] = v
					nxt[np] = head[ng & mask]
					head[ng & mask] = np
					np += 1
					pending += 1
			v = nb[base + 7]
			if v >= 0:
				ng = cur + nbc[base + 7]
				if ng < g[v]:
					g[v] = ng
					if np == cap:
						cap += cap >> 1
						cel.resize(cap)
						nxt.resize(cap)
					cel[np] = v
					nxt[np] = head[ng & mask]
					head[ng & mask] = np
					np += 1
					pending += 1
			if hl[u] != 0:
				for ln in _links[u]:
					var v2 := int(ln[0])
					var ng2 := cur + sea
					if ng2 < g[v2]:
						g[v2] = ng2
						if np == cap:
							cap += cap >> 1
							cel.resize(cap)
							nxt.resize(cap)
						cel[np] = v2
						nxt[np] = head[ng2 & mask]
						head[ng2 & mask] = np
						np += 1
						pending += 1
		cur += 1
	_fields[key] = g
	return g


## Next cell from c down the field (the neighbour, or sea link, with the
## lowest value; ties by neighbour order), -1 at the bottom.
static func downhill(fld: PackedInt32Array, c: int, sea: int, water: bool = false) -> int:
	ensure()
	var nb := _nb
	if water:
		_water_tables()
		if not _nbw.is_empty():
			nb = _nbw
	var best := -1
	var bv := fld[c]
	for k in 8:
		var v := nb[c * 8 + k]
		if v >= 0 and fld[v] < bv:
			bv = fld[v]
			best = v
	if _links.has(c):
		for ln in _links[c]:
			var v2 := int(ln[0])
			if fld[v2] + sea <= fld[c] and fld[v2] < bv:
				bv = fld[v2]
				best = v2
	return best


static func _push(heap: Array[int], v: int) -> void:
	heap.append(v)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if heap[p] <= v:
			break
		heap[i] = heap[p]
		i = p
	heap[i] = v


static func _pop(heap: Array[int]) -> int:
	var top := heap[0]
	var last: int = heap.pop_back()
	var n := heap.size()
	if n == 0:
		return top
	var i := 0
	while true:
		var l := 2 * i + 1
		if l >= n:
			break
		var r := l + 1
		var c := l if r >= n or heap[l] <= heap[r] else r
		if heap[c] >= last:
			break
		heap[i] = heap[c]
		i = c
	heap[i] = last
	return top
