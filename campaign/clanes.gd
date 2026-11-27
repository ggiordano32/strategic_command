extends RefCounted
## Sea lanes as routes through the sea (2026-10-22): the data is
## CData.SEA_LANES (port to port) and CData.SEA_LANE_EXITS (a port out to the
## open sea at the map's edge); this turns a lane into the sea cells it
## sails. Pure integer maths on the nav grid (no state, no Nodes): the map
## view smooths and draws them, and the rules for raiding and blockading a
## lane (a later step) and a navy read the same cells. Pack-agnostic: Rome's
## lanes and the West's use the same code.
##
## A lane never crosses land: A* over sea cells (8-connected, a diagonal needs
## both orthogonal cells to be sea), the cost 10 / 14 a step plus a penalty
## next to land (a ship keeps off the coast: round the islands, not along
## their beaches). Ties by cell index, so the route is the same everywhere.
##
## Lane trade, raids (2026-10-22, the second step; the state functions at the
## foot of this file). Lane ids: 0 .. n - 1 are CData.SEA_LANES, n .. n + m - 1
## the SEA_LANE_EXITS. A port-to-port lane pays (level_a + level_b) x
## LANE_BASE gold a turn (a SEA_LANE_TRADE row overrides), half to each end
## port's owner (the whole value to one owner holding both); a besieged or
## blockaded port's half is not paid; a lane between ports whose owners are at
## war pays neither (2026-10-23, no trade with the enemy); (2026-11-09, lanes trade by agreement, state
## format 10 only: by_agreement) a lane between ports of two owners pays, and carries sails on the map, only
## while they have a trade agreement or an alliance (dip TRADE or ALLIED; one team trades as always): at mere
## peace it pays neither (idle). An unowned end (an independent's town, owner -1) is never paid and does not
## stop the owned end's half, as before; the tribes and the Brethren are factions and need the agreement like
## anyone. Formats 6 and 8 (no "regard") keep the old rule: any two owners not at war trade. A fleet at war with an end port's owner
## lying on one of the lane's cells at the end of the turn RAIDS it: each half
## still paid is cut by LANE_RAID_PCT %, and the raider's owner takes
## LANE_RAID_TAKE % of what it cut from owners it is at war with. Everything is
## read from the state (fleet cells, ports, the blockade marks), nothing is
## stored: two clients with the same state agree.

const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CState := preload("res://campaign/cstate.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CDip := preload("res://campaign/cdip.gd")

const COAST_PEN_1 := 20   # a sea cell next to land
const COAST_PEN_2 := 10   # ... two cells off the land
const COAST_PEN_3 := 4    # ... three cells off

static var _stamp := -1   # CData.gen the tables below belong to (a pack switch bumps it)
static var _pen := PackedInt32Array()
static var _pp := PackedInt32Array()   # _pen with a border of -1 (rows of width + 2), for _search
static var _routes := {}   # a * CGrid.PACK + b -> PackedInt32Array
static var _open := PackedByteArray()   # 1: a sea cell of a sea of OPEN_SEA cells or more (not a lake or a lagoon)
const OPEN_SEA := 300


## (2026-11-27) The lanes' tables are built in slices of a fixed amount of work (TAB_UNITS, counted in cells, no
## clock): _ensure_step(n) works through n units and says whether the tables are ready; _ensure() finishes the
## build in the call (so a rule gets the tables whole, as it always did). The build keeps its working arrays in a
## Tab object and hands the tables over whole at its end (_stamp, _routes, _pp, _pen, _open are set together), so a
## rule between two slices sees either the old state or the complete new one.
const TAB_UNITS := 80000

## Node expansions a warm-up step of a lane's search works through.
const LANE_NODES := 3000

class Tab extends RefCounted:
	var gen := 0
	var stage := 0
	var w := 0
	var h := 0
	var wp := 0
	var npad := 0
	var reg := PackedInt32Array()
	var dist := PackedByteArray()
	var front := PackedInt32Array()
	var fi := 0
	var lim := 0
	var y := 0
	var pp := PackedInt32Array()
	var pen := PackedInt32Array()
	var open := PackedByteArray()
	var seen := PackedByteArray()
	var comp := PackedInt32Array()
	var ci := 0
	var c0 := 0
	var in_comp := false
	var big := 0


static var _tab: Tab = null   # the build in progress


## True when the tables are built for this pack.
static func _tables_ready() -> bool:
	return _stamp == CData.gen and not _pen.is_empty()


static func _ensure() -> void:
	if _tables_ready():
		return
	while not _ensure_step(1 << 30):
		pass


## Works through at most `units` of the tables' build; true when the tables are ready (nothing left to do).
static func _ensure_step(units: int) -> bool:
	if _tables_ready():
		return true
	var t := _tab
	if t != null and t.gen != CData.gen:
		t = null
	if t == null:
		t = Tab.new()
		_tab = t
		t.gen = CData.gen
		t.w = CGrid.width()
		t.h = CGrid.height()
		t.wp = t.w + 2
		t.npad = t.wp * (t.h + 2)
		t.reg = CGrid.region_table()
	var w := t.w
	var h := t.h
	var wp := t.wp
	var npad := t.npad
	var left := units
	# (2026-11-26, the 10 px grid made fast) Built on the padded grid (cell (x, y) at (y + 1) * wp + x + 1, a border
	# all round that is neither land nor sea), so no step needs a bounds test; the same values cell by cell.
	if t.stage == 0:
		# Distance to land in cells (to 3) by a breadth-first flood from the land cells (the border: 254, never entered).
		if t.y == 0 and t.dist.is_empty():
			t.dist.resize(npad)
			t.dist.fill(254)
			t.lim = CGrid.m(3)  # (the bands are old cells wide: x CGrid.s())
			left -= npad / 8
		var dist := t.dist
		var front := t.front
		var reg := t.reg
		t.dist = PackedByteArray()
		t.front = PackedInt32Array()
		while t.y < h and left > 0:
			var y := t.y
			var i0 := y * w
			var p0 := (y + 1) * wp + 1
			for x in w:
				if reg[i0 + x] != -1:
					dist[p0 + x] = 0
					front.append(p0 + x)
				else:
					dist[p0 + x] = 255
			t.y += 1
			left -= w
		t.dist = dist
		t.front = front
		if t.y < h:
			return false
		t.stage = 1
	if t.stage == 1:
		var dist := t.dist
		var front := t.front
		t.dist = PackedByteArray()
		t.front = PackedInt32Array()
		var off8 := PackedInt32Array([-wp - 1, -wp, -wp + 1, -1, 1, wp - 1, wp, wp + 1])
		var lim := t.lim
		var fi := t.fi
		while fi < front.size() and left > 0:
			var u := front[fi]
			fi += 1
			left -= 4
			var du := dist[u]
			if du >= lim:
				continue
			for k in 8:
				var q := u + off8[k]
				if dist[q] == 255:
					dist[q] = du + 1
					front.append(q)
		t.dist = dist
		t.front = front
		t.fi = fi
		if fi < front.size():
			return false
		t.stage = 2
		t.y = 0
		t.pp.resize(npad)
		t.pp.fill(-1)
		left -= npad / 8
	if t.stage == 2:
		var dist := t.dist
		var pp := t.pp
		var pen := t.pen
		t.pp = PackedInt32Array()
		t.pen = PackedInt32Array()
		var m1 := CGrid.m(1)
		var m2_ := CGrid.m(2)
		var lim := t.lim
		while t.y < h and left > 0:
			var y := t.y
			var p0 := (y + 1) * wp + 1
			for x in w:
				var d := dist[p0 + x]
				var pv := 0
				if d == 0:
					pv = -1
				elif d <= m1:
					pv = COAST_PEN_1
				elif d <= m2_:
					pv = COAST_PEN_2
				elif d <= lim:
					pv = COAST_PEN_3
				pp[p0 + x] = pv
			pen.append_array(pp.slice(p0, p0 + w))
			t.y += 1
			left -= w
		t.pp = pp
		t.pen = pen
		if t.y < h:
			return false
		t.stage = 3
		t.dist = PackedByteArray()   # (not needed again)
		t.front = PackedInt32Array()
		# The open sea: 4-connected seas of OPEN_SEA cells or more.
		t.open.resize(w * h)
		t.seen.resize(npad)
		t.big = CGrid.m2(OPEN_SEA)
		left -= npad / 4
	if t.stage == 3:
		var pp := t.pp
		var seen := t.seen
		var comp := t.comp
		var open := t.open
		t.pp = PackedInt32Array()
		t.seen = PackedByteArray()
		t.comp = PackedInt32Array()
		t.open = PackedByteArray()
		var off4 := PackedInt32Array([-wp, 1, wp, -1])
		var c0 := t.c0
		var ci := t.ci
		var in_comp := t.in_comp
		while left > 0 and (in_comp or c0 < npad):
			if not in_comp:
				var c := c0
				c0 += 1
				left -= 1
				if pp[c] < 0 or seen[c] != 0:
					continue
				comp.resize(1)
				comp[0] = c
				seen[c] = 1
				ci = 0
				in_comp = true
			if ci < comp.size():
				while ci < comp.size() and left > 0:
					var u := comp[ci]
					ci += 1
					left -= 4
					for k in 4:
						var q := u + off4[k]
						if pp[q] >= 0 and seen[q] == 0:
							seen[q] = 1
							comp.append(q)
			if ci >= comp.size():
				if comp.size() >= t.big:
					for u in comp:
						open[(u / wp - 1) * w + u % wp - 1] = 1
					left -= comp.size()
				in_comp = false
		t.pp = pp
		t.seen = seen
		t.comp = comp
		t.open = open
		t.c0 = c0
		t.ci = ci
		t.in_comp = in_comp
		if in_comp or c0 < npad:
			return false
	# Hand the tables over whole.
	_stamp = t.gen
	_routes = {}
	_cur = null
	_pp = t.pp
	_pen = t.pen
	_open = t.open
	_tab = null
	return true


## The cells of the route from cell a to cell b (port cells, land: some touch
## the sea only at a corner or lie a cell or two inland, a river port): a, the
## sea cells from the sea cell nearest a to the one nearest b, b. Empty when
## the sea does not join them. The whole result in the call: a search of the same route that route_step has
## begun is finished here; a search of another route in progress is not disturbed (this one runs apart).
static func route(a: int, b: int) -> PackedInt32Array:
	_ensure()
	var key := a * CGrid.PACK + b
	if _routes.has(key):
		return _routes[key]
	if _cur != null and _cur_key == key:
		while not route_step(a, b, 1 << 30):
			pass
		return _routes[key]
	var sa := -1
	var sb := -1
	var mid := PackedInt32Array()
	if a >= 0 and b >= 0:
		sa = sea_cell_near(CGrid.cx(a), CGrid.cy(a))
		sb = sea_cell_near(CGrid.cx(b), CGrid.cy(b))
		mid = _search(sa, sb) if sa >= 0 and sb >= 0 else PackedInt32Array()
	return _store_route(key, a, b, sa, sb, mid)


## (2026-11-27) The route from a to b by a search in slices: works through at most `n` node expansions of it and
## says whether route(a, b) is now known (the same route route() gives, element by element). The search in
## progress lives in _cur (one at a time); a step for another route first finishes the one begun.
static func route_step(a: int, b: int, n: int) -> bool:
	_ensure()
	var key := a * CGrid.PACK + b
	if _routes.has(key):
		return true
	if _cur != null and _cur_key != key:
		var ka := _cur_a
		var kb := _cur_b
		while not route_step(ka, kb, 1 << 30):
			pass
	if _cur == null:
		_cur_key = key
		_cur_a = a
		_cur_b = b
		_cur_sa = -1
		_cur_sb = -1
		if a >= 0 and b >= 0:
			_cur_sa = sea_cell_near(CGrid.cx(a), CGrid.cy(a))
			_cur_sb = sea_cell_near(CGrid.cx(b), CGrid.cy(b))
		if _cur_sa < 0 or _cur_sb < 0:
			_store_route(key, a, b, _cur_sa, _cur_sb, PackedInt32Array())
			return true
		_cur = _srch_new(_cur_sa, _cur_sb)
	if not _srch_run(_cur, n):
		return false
	var mid: PackedInt32Array = _cur.result
	var sa := _cur_sa
	var sb := _cur_sb
	_store_route(key, a, b, sa, sb, mid)
	return true


static var _cur: Srch = null   # the sliced search in progress (route_step's)
static var _cur_key := 0
static var _cur_a := 0
static var _cur_b := 0
static var _cur_sa := 0
static var _cur_sb := 0


static func _store_route(key: int, a: int, b: int, sa: int, sb: int, mid: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	if not mid.is_empty():
		if a != sa:
			out.append(a)
		out.append_array(mid)
		if b != sb:
			out.append(b)
	_routes[key] = out
	if _cur != null and _cur_key == key:
		_cur = null
	return out


## The two cells lane i of CData.SEA_LANES joins, as route() takes them.
static func lane_ends(i: int) -> Array:
	var pair: Array = CData.SEA_LANES[i]
	return [CGrid.port(CData.region_index(pair[0])), CGrid.port(CData.region_index(pair[1]))]


## The two cells exit i of CData.SEA_LANE_EXITS joins.
static func exit_ends(i: int) -> Array:
	var ex: Array = CData.SEA_LANE_EXITS[i]
	return [CGrid.port(CData.region_index(str(ex[0]))), sea_cell_near(int(ex[1]) * CGrid.s(), int(ex[2]) * CGrid.s())]  # (old-cell coordinates)


## Lane i of CData.SEA_LANES.
static func lane(i: int) -> PackedInt32Array:
	var e := lane_ends(i)
	return route(e[0], e[1])


## Exit i of CData.SEA_LANE_EXITS ([port region key, grid x, grid y]): the
## port out to the sea cell nearest that grid cell.
static func exit_lane(i: int) -> PackedInt32Array:
	var e := exit_ends(i)
	return route(e[0], e[1])


## Lane i / exit i by a search in slices of at most n expansions: true when its route is known (lane(i) then costs
## nothing). The warm-up's steps (CAI.warm_next).
static func lane_step(i: int, n: int) -> bool:
	var e := lane_ends(i)
	return route_step(e[0], e[1], n)


static func exit_step(i: int, n: int) -> bool:
	_ensure()
	var e := exit_ends(i)
	return route_step(e[0], e[1], n)


static func _h(c: int, g: int, w: int) -> int:
	var dx := absi(c % w - g % w)
	var dy := absi(c / w - g / w)
	return (10 * maxi(dx, dy) + 4 * mini(dx, dy)) * 3 / 2   # a little greedy: a lane need not be the exact optimum


## A search in progress (all its working arrays; _srch_run takes them into locals for a slice and hands them back).
class Srch extends RefCounted:
	var done := false
	var result := PackedInt32Array()
	var a := 0
	var w := 0
	var wp := 0
	var ap := 0
	var bp := 0
	var bx := 0
	var by := 0
	var g := PackedInt32Array()
	var prev := PackedInt32Array()
	var head := PackedInt32Array()
	var cel := PackedInt32Array()
	var nxt := PackedInt32Array()
	var act := PackedInt32Array()
	var np := 0
	var pcap := 4096
	var hsz := 0
	var cur := 0
	var qn := 0
	var nodes := 0
	var max_nodes := 0
	var found := false


static func _search(a: int, b: int) -> PackedInt32Array:
	var s := _srch_new(a, b)
	while not _srch_run(s, 1 << 30):
		pass
	return s.result


static func _srch_new(a: int, b: int) -> Srch:
	var s := Srch.new()
	var w := CGrid.width()
	var h := CGrid.height()
	var n := w * h
	if a < 0 or b < 0 or a >= n or b >= n:
		s.done = true
		return s
	# (2026-11-26, the 10 px grid made fast) The search runs on the padded grid _pp (cell (x, y) at (y + 1) * wp + x +
	# 1): a step off the map meets the border's -1, as a land cell, so there are no bounds tests; padded indices keep
	# the cells' order, so the ties break as before. The open list is CGrid._find_cheapest's (the heap's order).
	var wp := w + 2
	var npad := _pp.size()
	s.a = a
	s.w = w
	s.wp = wp
	s.g.resize(npad)
	s.g.fill(1 << 30)
	s.prev.resize(npad)
	s.prev.fill(-1)
	s.ap = (a / w + 1) * wp + a % w + 1
	s.bp = (b / w + 1) * wp + b % w + 1
	s.bx = b % w + 1
	s.by = b / w + 1
	s.g[s.ap] = 0
	s.cur = _h(a, b, w)
	s.hsz = maxi(s.cur + 1, 64) * 2
	s.head.resize(s.hsz)
	s.head.fill(-1)
	s.cel.resize(s.pcap)
	s.nxt.resize(s.pcap)
	s.act = PackedInt32Array([-s.ap])
	s.qn = 1
	s.max_nodes = CGrid.m2(40000)
	return s


## Runs at most n node expansions of search s (in the order of the one-piece search: every tie-break the same);
## true when it has finished (s.result is the route, empty when none).
static func _srch_run(s: Srch, n: int) -> bool:
	if s.done:
		return true
	var wp := s.wp
	var w := s.w
	var pen := _pp
	var offs := PackedInt32Array()
	var dxs := PackedInt32Array()
	var dys := PackedInt32Array()
	for k in 8:
		offs.append(CGrid.DY[k] * wp + CGrid.DX[k])
		dxs.append(CGrid.DX[k])
		dys.append(CGrid.DY[k] * wp)
	var ap := s.ap
	var bp := s.bp
	var bx := s.bx
	var by := s.by
	# (the arrays are moved into locals, not shared: a shared packed array is copied on its first write)
	var g := s.g
	var prev := s.prev
	var head := s.head
	var cel := s.cel
	var nxt := s.nxt
	var act := s.act
	s.g = PackedInt32Array()
	s.prev = PackedInt32Array()
	s.head = PackedInt32Array()
	s.cel = PackedInt32Array()
	s.nxt = PackedInt32Array()
	s.act = PackedInt32Array()
	var np := s.np
	var pcap := s.pcap
	var hsz := s.hsz
	var cur := s.cur
	var qn := s.qn
	var found := s.found
	var nodes := s.nodes
	var max_nodes := s.max_nodes
	var steps := 0
	var paused := false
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
		var du := absi(u % wp - bx)
		var eu := absi(u / wp - by)
		if cur != gu + (10 * maxi(du, eu) + 4 * mini(du, eu)) * 3 / 2:
			continue
		if u == bp:
			found = true
			break
		nodes += 1
		if nodes > max_nodes:
			break
		for k in 8:
			var v := u + offs[k]
			var pv := pen[v]
			if pv < 0:
				continue
			if k % 2 == 1 and (pen[u + dxs[k]] < 0 or pen[u + dys[k]] < 0):
				continue  # a diagonal needs both orthogonal cells open
			var ng := gu + (10 if k % 2 == 0 else 14) + pv
			if ng < g[v]:
				g[v] = ng
				prev[v] = u
				var dx := absi(v % wp - bx)
				var dy := absi(v / wp - by)
				var f := ng + (10 * maxi(dx, dy) + 4 * mini(dx, dy)) * 3 / 2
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
		steps += 1
		if steps >= n:
			paused = true
			break
	if paused and qn > 0:
		s.g = g
		s.prev = prev
		s.head = head
		s.cel = cel
		s.nxt = nxt
		s.act = act
		s.np = np
		s.pcap = pcap
		s.hsz = hsz
		s.cur = cur
		s.qn = qn
		s.found = found
		s.nodes = nodes
		return false
	s.done = true
	if not found:
		return true
	var cells: Array = []
	var c := bp
	while c != ap:
		cells.push_front((c / wp - 1) * w + c % wp - 1)
		c = prev[c]
	cells.push_front(s.a)
	s.result = PackedInt32Array(cells)
	return true


## Cell c is open sea (not land, a lake or a lagoon).
static func is_open(c: int) -> bool:
	_ensure()
	return c >= 0 and c < _open.size() and _open[c] != 0


## The sea cell nearest to (x, y) in cells (ring search), -1 none.
static func sea_cell_near(x: int, y: int) -> int:
	_ensure()
	x = clampi(x, 0, CGrid.width() - 1)
	y = clampi(y, 0, CGrid.height() - 1)
	for r in CGrid.m(40):
		var best := -1
		var bd := 1 << 30
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := CGrid.at(x + dx, y + dy)
				if c >= 0 and _open[c] != 0 and dx * dx + dy * dy < bd:
					bd = dx * dx + dy * dy
					best = c
		if best >= 0:
			return best
	return -1


# ------------------------------------------------------------ lane trade ---

static var _map_stamp := -1
static var _on_lane := {}   # cell -> [lane ids] (ascending)


static func count() -> int:
	return CData.SEA_LANES.size()


## Lane ids: the port lanes, then the exits.
static func total() -> int:
	return CData.SEA_LANES.size() + CData.SEA_LANE_EXITS.size()


static func is_exit(id: int) -> bool:
	return id >= CData.SEA_LANES.size()


## The lane's cells (route(), port cell first).
static func cells_of(id: int) -> PackedInt32Array:
	return lane(id) if id < CData.SEA_LANES.size() else exit_lane(id - CData.SEA_LANES.size())


static var _tab_stamp := -1
static var _ea := PackedInt32Array()   # lane id -> end region a / b (an exit's b is -1)
static var _eb := PackedInt32Array()
static var _ov := PackedInt32Array()   # lane id -> its SEA_LANE_TRADE value, -1 none


static func _ensure_tab() -> void:
	if _tab_stamp == CData.gen and _ea.size() == total():
		return
	_tab_stamp = CData.gen
	_ea = PackedInt32Array()
	_eb = PackedInt32Array()
	_ov = PackedInt32Array()
	for id in total():
		if id < CData.SEA_LANES.size():
			var pair: Array = CData.SEA_LANES[id]
			_ea.append(CData.region_index(pair[0]))
			_eb.append(CData.region_index(pair[1]))
			var v := -1
			for row in CData.SEA_LANE_TRADE:
				if (row[0] == pair[0] and row[1] == pair[1]) or (row[0] == pair[1] and row[1] == pair[0]):
					v = int(row[2])
					break
			_ov.append(v)
		else:
			_ea.append(CData.region_index(str(CData.SEA_LANE_EXITS[id - CData.SEA_LANES.size()][0])))
			_eb.append(-1)
			_ov.append(-1)


## The lane's end regions [a, b]; an exit's b is -1.
static func ends(id: int) -> Array:
	_ensure_tab()
	return [_ea[id], _eb[id]]


## "Havana - Veracruz" (an exit: "Havana - the sea").
static func lane_name(id: int) -> String:
	var e := ends(id)
	return "%s - %s" % [str(CData.REGIONS[int(e[0])]["city"]),
		str(CData.REGIONS[int(e[1])]["city"]) if int(e[1]) >= 0 else "the open sea"]


## The lane's sea cells that fleets can sail (CFleet.is_sea), in route order.
static func sea_cells(id: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in cells_of(id):
		if CFleet.is_sea(c):
			out.append(c)
	return out


static func _ensure_map() -> void:
	if _map_stamp == CData.gen and not _on_lane.is_empty():
		return
	_map_stamp = CData.gen
	_on_lane = {}
	for id in total():
		for c in cells_of(id):
			if not _on_lane.has(c):
				_on_lane[c] = []
			if not (_on_lane[c] as Array).has(id):
				(_on_lane[c] as Array).append(id)


## The lane ids that have cell c on their route (ascending).
static func lanes_at(c: int) -> Array:
	_ensure_map()
	return _on_lane.get(c, [])


static func on_lane(id: int, c: int) -> bool:
	return lanes_at(c).has(id)


## The trade a turn lane id (a port lane) is worth: its SEA_LANE_TRADE row, else
## (level_a + level_b) x LANE_BASE at the ports' levels now. 0 for an exit.
static func base_value(st: Dictionary, id: int) -> int:
	if is_exit(id):
		return 0
	_ensure_tab()
	if _ov[id] >= 0:
		return _ov[id]
	return (int(st["regions"][_ea[id]]["level"]) + int(st["regions"][_eb[id]]["level"])) * CData.LANE_BASE


## Fleet fl may raid at all: ships, not the flota, not in a pending sea battle.
static func _can_raid(fl: Dictionary) -> bool:
	return not (fl["ships"] as Array).is_empty() and not fl.has("flota") and not fl.has("busy")


## Faction f is hostile to lane id: at war with an end port's owner (an exit:
## or with the flota's owner, so the flota's way home can be watched).
static func hostile(st: Dictionary, f: int, id: int) -> bool:
	_ensure_tab()
	for x in [_ea[id], _eb[id]]:
		if x >= 0:
			var o := CState.owner(st, x)
			if o >= 0 and CState.at_war(st, f, o):
				return true
	if is_exit(id) and st.has("fleets"):
		for fl in CFleet.fleets(st):
			if fl.has("flota") and CState.at_war(st, f, int(fl["f"])):
				return true
	return false


## Lane id -> the fleet raiding it now (the lowest fleet id lying on one of its
## cells and hostile to it); only lanes with a raider are keys.
static func raiders(st: Dictionary) -> Dictionary:
	var out := {}
	if not st.has("fleets"):
		return out
	for fl in CFleet.fleets(st):
		if not _can_raid(fl):
			continue
		for id in lanes_at(CFleet.cell(fl)):
			if not out.has(id) and hostile(st, int(fl["f"]), int(id)) and not _tutorial_spared(st, int(fl["f"]), int(id)):
				out[id] = fl
	return out


## (The guided first campaign, cai.gd tutorial_shield) An AI fleet raids no lane that ends at a port of a human the
## tutorial's shield covers (as CSea.update_blockades: no blockade of such a port).
static func _tutorial_spared(st: Dictionary, f: int, id: int) -> bool:
	var sets: Dictionary = st["settings"]
	if int(sets.get("tutorial", 0)) == 0 or CState.is_human(st, f) or int(st["turn"]) >= int(sets.get("tutorial_turns", 10)):
		return false
	for x in [_ea[id], _eb[id]]:
		if x >= 0 and CState.is_human(st, CState.owner(st, x)):
			return true
	return false


## Port lane id joins two ports whose owners are at war: it pays nothing to
## either while the war lasts (an exit, or an unowned end, never).
static func at_war(st: Dictionary, id: int) -> bool:
	if is_exit(id):
		return false
	_ensure_tab()
	var oa := CState.owner(st, _ea[id])
	var ob := CState.owner(st, _eb[id])
	return oa >= 0 and ob >= 0 and oa != ob and CState.at_war(st, oa, ob)


## (2026-11-09) The lanes trade by agreement: a format 10 state (the diplomacy's trust arrays, CDip.on). Older
## formats trade at mere peace as they always did.
static func by_agreement(st: Dictionary) -> bool:
	return CDip.on(st) and not at_peace


## Test tool (tests/campaign_sim.gd --lanes-at-peace, with the LANE_TREATY_* knobs at 0: the rules before
## 2026-11-09 exactly): the lanes pay at mere peace in every format. Never set by the rules or the game.
static var at_peace := false


## Owners oa and ob (both >= 0) trade along a lane between their ports: one owner or one team, else not at war
## and (by_agreement) a trade agreement or an alliance between them.
static func trades(st: Dictionary, oa: int, ob: int) -> bool:
	if oa == ob or CState.same_team(st, oa, ob):
		return true
	if CState.at_war(st, oa, ob):
		return false
	return not by_agreement(st) or CState.dip(st, oa, ob) >= CState.TRADE


## Port lane id joins ports of two owners at peace with no trade agreement or alliance (by_agreement): it pays
## nothing and carries no sail until they sign one (an exit, an unowned end, one owner, at war: never).
static func idle(st: Dictionary, id: int) -> bool:
	if is_exit(id) or not by_agreement(st):
		return false
	_ensure_tab()
	var oa := CState.owner(st, _ea[id])
	var ob := CState.owner(st, _eb[id])
	return oa >= 0 and ob >= 0 and not CState.at_war(st, oa, ob) and not trades(st, oa, ob)


## What the port lanes between f's ports and g's are worth a turn to each: [gold to f, gold to g, lanes] (each
## lane's halves at its value now, a blockaded or besieged port's half not counted, raids not; whatever their
## diplomacy). What a trade agreement opens at mere peace, what the lanes pay while trading; the AI's treaty
## valuation (CAI) and the diplomacy row read it.
static func treaty_value(st: Dictionary, f: int, g: int) -> Array:
	var out := [0, 0, 0]
	if CData.SEA_LANES.is_empty() or f < 0 or g < 0 or f == g:
		return out
	_ensure_tab()
	for id in count():
		var oa := CState.owner(st, _ea[id])
		var ob := CState.owner(st, _eb[id])
		if not ((oa == f and ob == g) or (oa == g and ob == f)):
			continue
		var v := base_value(st, id)
		if v <= 0:
			continue
		var ha := v / 2
		var hb := v - v / 2
		if int(st["regions"][_ea[id]].get("bk", -1)) >= 0 or not CState.siege_at(st, _ea[id]).is_empty():
			ha = 0
		if int(st["regions"][_eb[id]].get("bk", -1)) >= 0 or not CState.siege_at(st, _eb[id]).is_empty():
			hb = 0
		out[0] = int(out[0]) + (ha if oa == f else hb)
		out[1] = int(out[1]) + (hb if oa == f else ha)
		out[2] = int(out[2]) + 1
	return out


## What lane id pays now: {v (its value), oa, ob (the end owners), pa, pb (what
## each end's owner receives), cuta, cutb (cut by a raid), la, lb (lost to a
## blockade or siege of that port), rid (the raider's fleet id, -1), rf (its
## faction), take (what the raider's owner takes)}. `rt`: raiders(st).
static func lane_state(st: Dictionary, id: int, rt: Dictionary) -> Dictionary:
	return _lane_state(st, id, rt, by_agreement(st))


## lane_state as the AI's raid valuation reads it (CAIFleet._lane_gold): a lane idle for want of a trade agreement is
## valued as if its owners traded (war still pays nothing). A raider holds a lane to deny its trade, and an idle lane
## may trade again the turn its owners sign. (2026-11-09, docs/AI.md 77: valued by the payment, the idle Carrera de
## Indias lanes drew the English and pirate raiders off from turn 1, England's fleets ranged out instead, and the
## West's pacing moved: England's income -22 %, the Miskito eliminated in 7 of 72; valued so, it is back.)
static func raid_state(st: Dictionary, id: int, rt: Dictionary) -> Dictionary:
	return _lane_state(st, id, rt, false)


static func _lane_state(st: Dictionary, id: int, rt: Dictionary, agree: bool) -> Dictionary:
	_ensure_tab()
	var a := _ea[id]
	var b := _eb[id]
	var v := base_value(st, id)
	var oa := CState.owner(st, a)
	var ob := CState.owner(st, b) if b >= 0 else -1
	var pa := v / 2 if oa >= 0 else 0
	var pb := (v - v / 2) if ob >= 0 else 0
	if oa >= 0 and ob >= 0 and (CState.at_war(st, oa, ob) or (agree and not trades(st, oa, ob))):
		pa = 0   # no trade with the enemy (at war), nor (format 10) without a trade agreement or an alliance
		pb = 0
	var la := 0
	var lb := 0
	if pa > 0 and (int(st["regions"][a].get("bk", -1)) >= 0 or not CState.siege_at(st, a).is_empty()):
		la = pa
		pa = 0
	if pb > 0 and (int(st["regions"][b].get("bk", -1)) >= 0 or not CState.siege_at(st, b).is_empty()):
		lb = pb
		pb = 0
	var out := {"v": v, "oa": oa, "ob": ob, "pa": pa, "pb": pb, "cuta": 0, "cutb": 0, "la": la, "lb": lb,
		"rid": -1, "rf": -1, "take": 0}
	if rt.has(id) and v > 0:
		var fl: Dictionary = rt[id]
		var rf := int(fl["f"])
		var ca := pa * CData.LANE_RAID_PCT / 100
		var cb := pb * CData.LANE_RAID_PCT / 100
		out["cuta"] = ca
		out["cutb"] = cb
		out["pa"] = pa - ca
		out["pb"] = pb - cb
		out["rid"] = int(fl["id"])
		out["rf"] = rf
		var tk := 0
		if oa >= 0 and CState.at_war(st, rf, oa):
			tk += ca
		if ob >= 0 and CState.at_war(st, rf, ob):
			tk += cb
		out["take"] = tk * CData.LANE_RAID_TAKE / 100
	return out


## Faction f's lane terms for income(): {in (what its ports' lanes pay it),
## lost (cut by raids, or unpaid for a blockaded or besieged port), take (what
## its raiders take), raided (lanes it raids now), lanes (lanes paying it)}.
static func income_parts(st: Dictionary, f: int) -> Dictionary:
	var out := {"in": 0, "lost": 0, "take": 0, "raided": 0, "lanes": 0}
	if CData.SEA_LANES.is_empty():
		return out
	var rt := raiders(st)
	_ensure_tab()
	for id in count():
		# (only the lanes that pay f or that f raids need working out)
		var raider_f: int = int((rt[id] as Dictionary)["f"]) if rt.has(id) else -1
		if raider_f != f and CState.owner(st, _ea[id]) != f and CState.owner(st, _eb[id]) != f:
			continue
		var ls := lane_state(st, id, rt)
		var mine := 0
		if int(ls["oa"]) == f:
			mine += int(ls["pa"])
			out["lost"] = int(out["lost"]) + int(ls["cuta"]) + int(ls["la"])
		if int(ls["ob"]) == f:
			mine += int(ls["pb"])
			out["lost"] = int(out["lost"]) + int(ls["cutb"]) + int(ls["lb"])
		if mine > 0:
			out["lanes"] = int(out["lanes"]) + 1
		out["in"] = int(out["in"]) + mine
		if int(ls["rf"]) == f:
			out["take"] = int(out["take"]) + int(ls["take"])
			out["raided"] = int(out["raided"]) + 1
	return out


# ------------------------------------------------------------- stations ---

## The lane cell fleet fl of faction f should lie on to hold lane id: its own
## cell when it is on the lane already, else the lane's sea cell nearest it
## (octile, ties by cell index) outside the zones of fleets at war (a coastal
## fleet only where it can keep to the coast); when every cell lies in an
## enemy zone the nearest of those (the voyage is then an attack). -1 none.
static func raid_station(st: Dictionary, f: int, fl: Dictionary, id: int) -> int:
	var here := CFleet.cell(fl)
	if on_lane(id, here):
		return here
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))  # (old cells, as CFleet's coastal tests)
	var best := -1
	var bd := 1 << 30
	var fb := -1
	var fbd := 1 << 30
	for c in sea_cells(id):
		if CFleet.coastal(fl) and (CFleet.coast_dist(c) > lim or not CFleet.coastal_link(here, c)):
			continue
		var d := CGrid.octile(here, c)
		if CFleet.zone_owner(st, f, c) >= 0:
			if d < fbd or (d == fbd and c < fb):
				fbd = d
				fb = c
		elif d < bd or (d == bd and c < best):
			bd = d
			best = c
	return best if best >= 0 else fb


## The lane cell `steps` cells on from the cell of `cells` nearest `from` (the
## route's end when it runs out); sea cells only. -1 when the route has none.
## A flota following its lane steers for this.
static func cell_ahead(cells: PackedInt32Array, from: int, steps: int) -> int:
	var seas: Array = []
	for c in cells:
		if CFleet.is_sea(c):
			seas.append(c)
	if seas.is_empty():
		return -1
	var bi := 0
	var bd := 1 << 30
	for i in seas.size():
		var d := CGrid.d2(int(seas[i]), from)
		if d < bd:
			bd = d
			bi = i
	return int(seas[mini(bi + maxi(steps, 1), seas.size() - 1)])


## The cells of lane id ordered to end at region r (reversed when r is the lane's
## first end); the exit lanes are ordered out from their port.
static func cells_to(id: int, r: int) -> PackedInt32Array:
	var cells := cells_of(id)
	if not is_exit(id) and int(ends(id)[0]) == r:
		var rev := PackedInt32Array()
		for i in range(cells.size() - 1, -1, -1):
			rev.append(cells[i])
		return rev
	return cells


## The port lane joining regions a and b (-1 none; the lowest id).
static func lane_between(a: int, b: int) -> int:
	for id in count():
		var e := ends(id)
		if (int(e[0]) == a and int(e[1]) == b) or (int(e[0]) == b and int(e[1]) == a):
			return id
	return -1


## The exit lane leaving region r's port (the SEA_LANE_EXITS index + count, -1 none).
static func exit_of(r: int) -> int:
	for j in CData.SEA_LANE_EXITS.size():
		if CData.region_index(str(CData.SEA_LANE_EXITS[j][0])) == r:
			return count() + j
	return -1
