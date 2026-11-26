extends RefCounted
## The overworld towns' plans (map-table style, view only, nothing here touches the campaign state).
## A town is assembled from kit pieces (tools/structures: pieces "p_<name>__y<k>" in the minis atlas) placed
## on the real terrain: site(r) is the static layout of region r's town (the footprint that fits its land, the
## streets, the house slots, the harbour shore, the fields), deterministic from the region index; plan(st, r)
## is what the state shows of it (size by level, walls, harbour, shipyard, the owner's culture). World
## coordinates are map pixels (y down); one metre of the pieces is K = 1.2 px, the same at every zoom, so a
## town is a part of the map: it scales with it and never outgrows its land (the footprint is cut by the
## coast, the neighbours' half way line and steep ground).
## Pieces face south (yaw 0, the door towards +y on the screen); yaw k turns them k * 45 degrees
## anticlockwise on the map (the same convention as the ships' headings).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CSea := preload("res://campaign/csea.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const MapGen := preload("res://sim/mapgen.gd")
const GeoFields := preload("res://game/campaign/geo_fields.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const Atlas := preload("res://game/minis_atlas.gd")
const CTown := preload("res://campaign/ctown.gd")
const TownRing := preload("res://game/campaign/town_ring.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const FortTraces := preload("res://sim/fort_traces.gd")   # (read only: the battle's star trace "fuerza", the shape of the chart's bastioned citadel)

## The decorative moored ships lying along a port's quay (no state behind them) are retired (2026-11-02, the owner:
## the "fake" drawn ships are clutter); true brings them back. Real docked fleets (minis_layer) are separate.
const MOORED_SHIPS := false
## The harbour's pieces by pack (kit piece names; "" = the pack draws none). The Rome pack points at the same kit pieces for now
## (stone mole = quay + pier, ship sheds = shed on slipway, lighthouse): new ancient models go in by changing names here only.
const HARBOUR_KIT := {
	"west": {"quay": "quay", "pier": "pier", "warehouse": "warehouse", "slip": "slipway", "shed": "shed", "crane": "crane",
		"light": "lighthouse", "boat": "rowboat", "hull": ""},
	"rome": {"quay": "quay", "pier": "pier", "warehouse": "warehouse", "slip": "slipway", "shed": "shed", "crane": "",
		"light": "lighthouse", "boat": "rowboat", "hull": "hullframe"},
}
const K := 1.2               # world px a metre
const NA := 24               # footprint radii (angles)
const R_FULL_M := 38.0       # the footprint of a level 2 town, metres
const SHADOW_DIR := Vector2(0.62, 0.78)   # the light is north-west: shadows fall south-east

## The wall pieces by pack and wall kind, the only place that names them (point Rome at new models by changing names
## here): "gate", "tower" (the curtain's towers), and for Rome's stone kinds "gate_tower" (flanks a gate), "every" (metres
## between towers), "arx_tower" / "arx_gate" / "keep" (the citadel's enclosure, level 3). The West's rows are what its
## walls always drew.
const WALL_KIT := {
	"west": {
		"pal": {"gate": "pal_gate", "tower": "pal_post"},
		"stone": {"gate": "stone_gate", "tower": "stone_tower"},
		"bast": {"gate": "bast_gate", "tower": "bast_point"},
	},
	"rome": {
		"pal": {"gate": "pal_gate", "tower": "pal_post"},
		"stone": {"gate": "stone_gate", "tower": "stone_tower", "gate_tower": "stone_tower", "every": 35.0},
		"stone_hi": {"gate": "stone_gate", "tower": "stone_tower", "gate_tower": "stone_tower", "every": 22.0,
			"arx_tower": "stone_tower", "arx_gate": "stone_gate", "keep": "tower_rome"},
	},
}

const WALL_COLS := ["wh", "oc", "bl", "co", "wh", "bl", "oc", "co"]

static var _gen := -1
static var _sites := {}
static var _plans := {}
static var _kmpx := 1.0       # px a km on the coast field
static var _coast := PackedByteArray()
static var _cw := 0
static var _ch := 0
static var _spx := 1.0
static var _neigh := {}       # grid flag -> Array of site points


static func _sync() -> void:
	if _gen == Geo.gen and _cw == GeoFields.fine_width() and _coast.size() > 0:
		return
	_gen = Geo.gen
	_sites = {}
	_plans = {}
	_neigh = {}
	GeoFields.ensure()
	_coast = GeoFields.coast()
	_cw = GeoFields.fine_width()
	_ch = GeoFields.fine_height()
	_spx = GeoFields.sample_px()
	_kmpx = Geo.PX_LAT / 111.32


## Land depth in px at world point p (negative: sea), from the coast field (nearest sample).
static func depth(p: Vector2) -> float:
	var ix := clampi(int(p.x / _spx), 0, _cw - 1)
	var iy := clampi(int(p.y / _spx), 0, _ch - 1)
	return (128.0 - float(_coast[iy * _cw + ix])) * _kmpx


## The same, bilinear (the shore line itself).
static func depth_f(p: Vector2) -> float:
	return -GeoFields.coast_km(p) * _kmpx


static func site_point(r: int, grid: bool) -> Vector2:
	if grid:
		var c := CGrid.site(r)
		var px := float(CGrid.cell_px())
		return Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)
	return Geo.site(r)


static func _neighbours(grid: bool) -> Array:
	if not _neigh.has(grid):
		var a: Array = []
		for r in CData.region_count():
			a.append(site_point(r, grid))
		_neigh[grid] = a
	return _neigh[grid]


## Kit piece kind of the town in the state: "town" (colonial), "native", "maya", "haven" or "roman".
static func style_of(st: Dictionary, r: int) -> String:
	return CTown.kind_of(st, r)


static var _pdf := {}


## The piece table row of a piece (the colour variants share one) in metres: collision radius, half width, half
## depth, height; [] when unknown. (The table is CTown.PD, decimetres.)
static func pd_of(name: String) -> Array:
	if _pdf.is_empty():
		for k in CTown.PD:
			var v: Array = CTown.PD[k]
			_pdf[k] = [float(v[0]) / 10.0, float(v[1]) / 10.0, float(v[2]) / 10.0, float(v[3]) / 10.0]
	if _pdf.has(name):
		return _pdf[name] as Array
	if name.begins_with("house_s"):
		return _pdf["house_s"] as Array
	if name.begins_with("house_m"):
		return _pdf["house_m"] as Array
	if name.begins_with("adobe"):
		return _pdf["adobe"] as Array
	return [1.0, 1.0, 1.0, 1.0] if not name.is_empty() else []


static func yaw_facing(d: Vector2) -> int:
	## The yaw whose front (south at yaw 0) faces map direction d (y down).
	var phi := atan2(-d.y, d.x)
	return posmod(int(round((phi + PI * 0.5) / (PI * 0.25))), 8)


static func yaw_along(d: Vector2) -> int:
	## Wall-like pieces (long along local x, a half turn symmetric): 0..3.
	var phi := atan2(-d.y, d.x)
	return posmod(int(round(phi / (PI * 0.25))), 4)


static func _dir8(k: int) -> Vector2:
	var a := float(k) * PI * 0.25
	return Vector2(cos(a), -sin(a))


## Footprint radius (px) towards angle a (radians, y down) of site s, linear between the NA samples.
static func rad_at(rad: PackedFloat32Array, a: float) -> float:
	var f := fposmod(a, TAU) / TAU * float(NA)
	var i := int(f) % NA
	var t := f - floorf(f)
	return lerpf(rad[i], rad[(i + 1) % NA], t)


## True when world point p lies inside the footprint of site s at the size factor `sc` (1: the full one).
static func inside(s: Dictionary, p: Vector2, sc: float = 1.0) -> bool:
	var d: Vector2 = p - (s["c"] as Vector2)
	var l := d.length()
	if l < 0.01:
		return true
	return l <= rad_at(s["rad"], atan2(d.y, d.x)) * sc * _lvl_dir(s, d / l, sc)


## The footprint scale in direction u (unit): the full size towards the harbour, `sc` elsewhere.
static func _lvl_dir(s: Dictionary, u: Vector2, sc: float) -> float:
	if sc >= 0.999:
		return 1.0
	var cd: Vector2 = s["cdir"]
	if cd == Vector2.ZERO or not bool(s["near_sea"]):
		return 1.0
	var w := clampf(u.dot(cd), 0.0, 1.0)
	return lerpf(1.0, 1.0 / sc, w * w)


static func _seed_rng(r: int, salt: int) -> RandomNumberGenerator:
	var g := RandomNumberGenerator.new()
	g.seed = 7919 * (r + 3) + 104729 * salt
	return g


static func _elev(p: Vector2) -> float:
	return GeoFields.elev_m(p)


static func _slope(p: Vector2) -> float:
	return GeoFields.slope_pct(p)


## The ray (unit u from p0) that stays on land (depth >= margin) and under the slope limit: the px it reaches.
static func _reach(p0: Vector2, u: Vector2, maxd: float, margin: float, slope_max: float) -> float:
	var d := 0.0
	var step := 2.0
	while d + step <= maxd:
		var q := p0 + u * (d + step)
		if depth(q) < margin or _slope(q) > slope_max:
			return d
		d += step
	return maxd


# ------------------------------------------------------------------ the static layout of a site

static func site(r: int, grid: bool) -> Dictionary:
	_sync()
	var key := r * 2 + (1 if grid else 0)
	if not _sites.has(key):
		_sites[key] = _from_baked(r) if grid and not CTown.site(r).is_empty() else _make_site(r, grid)
	return _sites[key]


## The generator's own site (what tools/town_bake.gd bakes into campaign/data/town_sites_<pack>.gd).
static func generate(r: int, grid: bool) -> Dictionary:
	_sync()
	return _make_site(r, grid)


## The unit vector a yaw (0..7) faces (the inverse of yaw_facing).
static func _yaw_vec(k: int) -> Vector2:
	var phi := float(k) * PI * 0.25 - PI * 0.5
	return Vector2(cos(phi), -sin(phi))


## A site rebuilt from the shared baked record (CTown.site): centimetres in the town's local frame back
## to map px (K / 100 px a centimetre). The same dictionary the generator makes, so the view draws it unchanged.
static func _from_baked(r: int) -> Dictionary:
	var b := CTown.baked(r)
	var m := K / 100.0
	var wc: Array = b["wc"]
	var c := Vector2(float(wc[0]) / 1000.0, float(wc[1]) / 1000.0)
	var s := {"r": r, "c": c}
	s["p0"] = c + _lv(b["p0"], m)
	var rad := PackedFloat32Array()
	for v in b["rad"]:
		rad.append(float(v) * m)
	s["rad"] = rad
	s["cdir"] = _uv(b["cdir"])
	s["cdist"] = float(int(b["cdist"])) * m if int(b["cdist"]) >= 0 else 1e9
	s["near_sea"] = int(b["near_sea"]) == 1
	s["hill"] = int(b["hill"]) == 1
	s["up"] = _uv(b["up"])
	s["axis"] = _uv(b["axis"])
	var streets: Array = []
	for ln in b["lines"]:
		streets.append(_line(ln, c, m))
	s["streets"] = streets
	s["plaza"] = c
	var rr: Array = []
	for ln in b["ring_road"]:
		rr.append(_line(ln, c, m))
	s["ring_road"] = rr
	var shore: Array = []
	var sh: PackedInt32Array = b["shore"]
	var sn: Array = b["shore_n"]
	for i in range(sh.size() / 2):
		shore.append([c + Vector2(float(sh[2 * i]), float(sh[2 * i + 1])) * m,
			Vector2(float(sn[3 * i]), float(sn[3 * i + 1])) / 1000.0, int(sn[3 * i + 2])])
	s["shore"] = shore
	var fields: Array = []
	for fl in b["fields"]:
		var fa: Array = fl
		var ctr := c + Vector2(float(fa[0]), float(fa[1])) * m
		var row := Vector2(float(fa[2]), float(fa[3])) / 10000.0
		var hl := float(fa[4]) * m
		var hw := float(fa[5]) * m
		var nrm := Vector2(-row.y, row.x)
		var quad := PackedVector2Array([ctr - row * hl - nrm * hw, ctr + row * hl - nrm * hw, ctr + row * hl + nrm * hw, ctr - row * hl + nrm * hw])
		fields.append({"ctr": ctr, "row": row, "hl": hl, "hw": hw, "quad": quad, "orchard": int(fa[6]) == 1})
	s["fields"] = fields
	s["church"] = c + _lv(b["church"], m)
	s["church_dir"] = _uv(b["church_dir"])
	var hi: Array = b["high"]
	s["fort"] = c + _lv(hi, m) if hi.size() == 2 else Vector2.ZERO
	s["slots"] = _lots(b["lots"], c, m)
	s["ring"] = _lots(b["ring"], c, m)
	s["clear_r"] = float(int(b["clear_r"])) * m
	return s


static func _lv(a: Array, m: float) -> Vector2:
	return Vector2(float(a[0]), float(a[1])) * m


static func _uv(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1])) / 10000.0


static func _line(a: Array, c: Vector2, m: float) -> PackedVector2Array:
	var pl := PackedVector2Array()
	for i in range(0, a.size(), 2):
		pl.append(c + Vector2(float(a[i]), float(a[i + 1])) * m)
	return pl


## House slots [x, y, yaw, size, hh, burn] -> the view's [pos, facing, index, hh, burn].
static func _lots(a: Array, c: Vector2, m: float) -> Array:
	var out: Array = []
	for lt in a:
		var l: Array = lt
		out.append([c + Vector2(float(l[0]), float(l[1])) * m, _yaw_vec(int(l[2])), out.size(), int(l[4]), int(l[5])])
	return out


static func _make_site(r: int, grid: bool) -> Dictionary:
	var rng := _seed_rng(r, 1)
	var p0 := site_point(r, grid)
	var neigh := _neighbours(grid)
	var rfull := R_FULL_M * K
	# The Voronoi half way line to the neighbours caps the radius in their direction.
	var near_pts: Array = []
	for q in range(neigh.size()):
		if q != r and p0.distance_to(neigh[q] as Vector2) < rfull * 3.2:
			near_pts.append(neigh[q])
	# a neighbour within about two town radii: both footprints shrink (they would overlap) and the centre never
	# drifts towards it
	var dn := 1e9
	for q in near_pts:
		dn = minf(dn, p0.distance_to(q as Vector2))
	if dn < rfull * 2.2:
		rfull *= clampf(dn / (rfull * 2.2), 0.42, 1.0)
	var best_c := p0
	var best_score := -1e9
	var best_rad := PackedFloat32Array()
	var offs: Array = [Vector2.ZERO]
	for oy in [-8.0, 0.0, 8.0]:
		for ox in [-8.0, 0.0, 8.0]:
			if ox != 0.0 or oy != 0.0:
				offs.append(Vector2(ox, oy))
	for off in offs:
		var oc: Vector2 = p0 + (off as Vector2)
		if depth(oc) < 2.5 and off != Vector2.ZERO:
			continue
		var toward := false
		for q in near_pts:
			if p0.distance_to(q as Vector2) < R_FULL_M * K * 2.2 and oc.distance_to(q as Vector2) < p0.distance_to(q as Vector2) - 1.0:
				toward = true
		if toward:
			continue
		var orad := _radii(oc, rfull, near_pts)
		var tot := 0.0
		for v in orad:
			tot += v
		var score := tot - 0.9 * (off as Vector2).length() - 0.12 * _slope(oc)
		for q in near_pts:   # crowded neighbours: stand apart (the plaza and main buildings move off the shared line)
			var dq0 := p0.distance_to(q as Vector2)
			if dq0 < rfull * 1.3:
				score += 1.6 * minf((oc.distance_to(q as Vector2) - dq0), 8.0)
		if score > best_score:
			best_score = score
			best_c = oc
			best_rad = orad
	var c := best_c
	var rad := best_rad
	# smooth (never wider than the land allows), a little irregular
	var sm := PackedFloat32Array()
	sm.resize(NA)
	for i in NA:
		var a: float = rad[(i + NA - 1) % NA]
		var b: float = rad[i]
		var d: float = rad[(i + 1) % NA]
		sm[i] = minf(b, (a + 2.0 * b + d) * 0.25 + 1.0) * rng.randf_range(0.93, 1.0)
	rad = sm
	var s := {"r": r, "c": c, "p0": p0, "rad": rad}
	# the sea: the nearest direction (24 rays on the coast field)
	var sea_d := 1e9
	var sea_u := Vector2.ZERO
	for i in 24:
		var a := TAU * float(i) / 24.0
		var u := Vector2(cos(a), sin(a))
		var d := 2.0
		while d < rfull * 1.6:
			if depth(c + u * d) < 0.0:
				break
			d += 2.0
		if d < rfull * 1.6 and d < sea_d:
			sea_d = d
			sea_u = u
	# refine the direction by the gradient of the depth field there
	if sea_u != Vector2.ZERO:
		var q := c + sea_u * sea_d
		var gx := depth_f(q + Vector2(3, 0)) - depth_f(q - Vector2(3, 0))
		var gy := depth_f(q + Vector2(0, 3)) - depth_f(q - Vector2(0, 3))
		var gv := Vector2(-gx, -gy)
		if gv.length() > 0.001:
			sea_u = (sea_u * 0.5 + gv.normalized() * 0.5).normalized()
	s["cdir"] = sea_u
	s["cdist"] = sea_d if sea_u != Vector2.ZERO else 1e9
	s["near_sea"] = sea_u != Vector2.ZERO and sea_d <= rfull * 1.12
	# ground: slope, the way up
	var gv2 := Vector2(_elev(c + Vector2(7, 0)) - _elev(c - Vector2(7, 0)), _elev(c + Vector2(0, 7)) - _elev(c - Vector2(0, 7)))
	var slope := _slope(c)
	var hi := -1e9
	var lo := 1e9
	for i in 16:
		var a := TAU * float(i) / 16.0
		var q := c + Vector2(cos(a), sin(a)) * rfull * 0.7
		if depth(q) < 2.0:
			continue
		var e := _elev(q)
		hi = maxf(hi, e)
		lo = minf(lo, e)
	var hill := slope >= 6.0 or (hi - lo) > 70.0
	s["hill"] = hill and gv2.length() > 0.5
	s["up"] = gv2.normalized() if gv2.length() > 0.001 else Vector2.ZERO
	# the street axis: along the contour on a hill, along the shore at a harbour, else seeded
	var axis := Vector2.RIGHT.rotated(rng.randf() * PI)
	if bool(s["hill"]):
		var up: Vector2 = s["up"]
		axis = Vector2(-up.y, up.x)
	elif bool(s["near_sea"]):
		axis = Vector2(-sea_u.y, sea_u.x)
	s["axis"] = axis
	_streets(s, rng)
	_shore(s, rng)
	_fields(s, rng)
	_slots(s, rng)
	# the area where map trees are cleared / drawn with the town, in world px
	s["clear_r"] = _max_rad(rad) * 1.16 + 6.0
	return s


static func _max_rad(rad: PackedFloat32Array) -> float:
	var m := 0.0
	for v in rad:
		m = maxf(m, v)
	return m


## The 24 footprint radii of a town centred at c.
static func _radii(c: Vector2, rfull: float, near_pts: Array) -> PackedFloat32Array:
	var rad := PackedFloat32Array()
	rad.resize(NA)
	for i in NA:
		var a := TAU * float(i) / float(NA)
		var u := Vector2(cos(a), sin(a))
		var cap := rfull
		for q in near_pts:
			var dq: Vector2 = (q as Vector2) - c
			var along := dq.dot(u)
			if along > 0.5:
				cap = minf(cap, 0.45 * dq.length_squared() / along)
		cap = maxf(cap, 8.0)
		rad[i] = maxf(_reach(c, u, cap, 1.8, 62.0) - 1.0, 5.0)
	return rad


## 2 to 4 streets: a main one through the plaza, cross streets (up the slope on a hill, down to the quay at a port).
static func _streets(s: Dictionary, rng: RandomNumberGenerator) -> void:
	var c: Vector2 = s["c"]
	var axis: Vector2 = s["axis"]
	var lines: Array = []
	var main := _walk(s, c, axis, rng)
	lines.append(main)
	var cross_n := 3
	var main_len := 0.0
	for i in range(main.size() - 1):
		main_len += (main[i] as Vector2).distance_to(main[i + 1])
	var nrm := Vector2(-axis.y, axis.x)
	if bool(s["near_sea"]):
		var cd: Vector2 = s["cdir"]
		if cd.dot(nrm) < 0.0:
			nrm = -nrm
	elif bool(s["hill"]):
		if (s["up"] as Vector2).dot(nrm) < 0.0:
			nrm = -nrm
	for k in cross_n:
		var t := rng.randf_range(0.2, 0.8)
		if k == 0:
			t = 0.5
		var base := _along(main, main_len * t)
		var dirs: Array = [nrm] if k == 0 else [nrm, -nrm]
		if k == 0:
			dirs = [nrm, -nrm]
		for dv in dirs:
			if k >= 2 and (dv as Vector2) == -nrm:
				continue
			var seg := _walk_one(s, base, dv as Vector2, rng)
			if seg.size() >= 3:
				lines.append(seg)
	s["streets"] = lines
	s["plaza"] = c
	s["ring_road"] = _ring_road(s)


## The second street ring (shown from level 1 in towns and Roman cities): runs of a loop at 0.55 of the footprint
## that stay on usable ground; a closed loop repeats its first point.
static func _ring_road(s: Dictionary) -> Array:
	var c: Vector2 = s["c"]
	var rad: PackedFloat32Array = s["rad"]
	var n := 56
	var ok: Array = []
	var pts: Array = []
	for i in n:
		var a := TAU * float(i) / float(n)
		var q := c + Vector2(cos(a), sin(a)) * rad_at(rad, a) * 0.56
		pts.append(q)
		ok.append(inside(s, q, 1.0) and depth(q) >= 3.5 and _slope(q) <= 40.0)
	var out: Array = []
	var start := 0
	while start < n and bool(ok[start]):
		start += 1
	if start >= n:
		var cl := PackedVector2Array()
		for q in pts:
			cl.append(q)
		cl.append(pts[0])
		out.append(cl)
		return out
	var cur := PackedVector2Array()
	for k in n:
		var i := (start + k) % n
		if bool(ok[i]):
			cur.append(pts[i])
		else:
			if cur.size() >= 4:
				out.append(cur)
			cur = PackedVector2Array()
	if cur.size() >= 4:
		out.append(cur)
	return out


static func _along(line: PackedVector2Array, dist: float) -> Vector2:
	var acc := 0.0
	for i in range(line.size() - 1):
		var d := line[i].distance_to(line[i + 1])
		if acc + d >= dist:
			return line[i].lerp(line[i + 1], (dist - acc) / maxf(d, 0.01))
		acc += d
	return line[line.size() - 1]


## A street through c both ways along dir (curving with the contour on a hill).
static func _walk(s: Dictionary, c: Vector2, dir: Vector2, rng: RandomNumberGenerator) -> PackedVector2Array:
	var a := _walk_one(s, c, -dir, rng)
	var b := _walk_one(s, c, dir, rng)
	var out := PackedVector2Array()
	for i in range(a.size() - 1, 0, -1):
		out.append(a[i])
	for i in b.size():
		out.append(b[i])
	return out


static func _walk_one(s: Dictionary, from: Vector2, dir: Vector2, rng: RandomNumberGenerator) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(from)
	var p := from
	var d := dir
	var ph := rng.randf() * TAU
	var step := 4.0
	var hill := bool(s["hill"])
	for i in 40:
		var nd := d
		if hill:
			var e1 := _elev(p + Vector2(5, 0)) - _elev(p - Vector2(5, 0))
			var e2 := _elev(p + Vector2(0, 5)) - _elev(p - Vector2(0, 5))
			var g := Vector2(e1, e2)
			if g.length() > 0.8:
				var tang := Vector2(-g.y, g.x).normalized()
				if tang.dot(d) < 0.0:
					tang = -tang
				# along a contour when the street runs across the slope, straight up it otherwise
				var across := absf(d.dot(g.normalized()))
				nd = (d * (0.55 + 0.4 * across) + tang * (0.45 - 0.4 * across)).normalized()
		nd = nd.rotated(sin(ph + float(i) * 0.35) * 0.05)
		d = d.lerp(nd, 0.6).normalized()
		p += d * step
		if not inside(s, p, 1.0) or depth(p) < 2.0 or _slope(p) > 55.0:
			break
		pts.append(p)
	return pts


## The shore beside the town (for a harbour): points along the shoreline, each [shore point, unit normal to the sea].
static func _shore(s: Dictionary, _rng: RandomNumberGenerator) -> void:
	var out: Array = []
	var cd: Vector2 = s["cdir"]
	if bool(s["near_sea"]):
		var c: Vector2 = s["c"]
		var tg := Vector2(-cd.y, cd.x)
		for t in range(-7, 8):
			var q0 := c + tg * float(t) * 6.0 * K * 0.78
			# find the shore along the normal: walk from inland to the sea
			var start := q0 - cd * 30.0
			var d := 0.0
			var hit := -1.0
			while d < 110.0:
				var q := start + cd * d
				if depth_f(q) < 0.0:
					hit = d
					break
				d += 1.5
			if hit < 0.0:
				continue
			# a hit that starts in the sea is no shore
			if depth_f(start) < 0.0:
				continue
			var sp := start + cd * (hit - 0.4)
			var gx := depth_f(sp + Vector2(2, 0)) - depth_f(sp - Vector2(2, 0))
			var gy := depth_f(sp + Vector2(0, 2)) - depth_f(sp - Vector2(0, 2))
			var nv := Vector2(-gx, -gy)
			nv = nv.normalized() if nv.length() > 0.001 else cd
			out.append([sp, nv, t])
	s["shore"] = out


## Field and orchard sites outside the streets, on gentle ground, rows along the contours.
static func _fields(s: Dictionary, rng: RandomNumberGenerator) -> void:
	var c: Vector2 = s["c"]
	var rad: PackedFloat32Array = s["rad"]
	var out: Array = []
	var a0 := rng.randf() * TAU
	var tries := 0
	var rm := _max_rad(rad)
	var cd: Vector2 = s["cdir"]
	var sea_bias := bool(s["near_sea"])
	while out.size() < 5 and tries < 60:
		tries += 1
		var a := a0 + float(tries) * 2.399
		var u := Vector2(cos(a), sin(a))
		if sea_bias and u.dot(cd) > 0.35:
			continue
		var dist := rad_at(rad, a) * rng.randf_range(0.98, 1.2) + 10.0 * K * 0.5
		var hl := rng.randf_range(8.0, 11.0) * K
		var hw := rng.randf_range(5.5, 7.5) * K
		var ctr := c + u * (dist + hw * 0.6)
		var row: Vector2
		if bool(s["hill"]) and (s["up"] as Vector2) != Vector2.ZERO:
			var up: Vector2 = s["up"]
			row = Vector2(-up.y, up.x)
		else:
			row = u.rotated(PI * 0.5 + rng.randf_range(-0.4, 0.4))
		var nrm := Vector2(-row.y, row.x)
		var quad := PackedVector2Array([ctr - row * hl - nrm * hw, ctr + row * hl - nrm * hw, ctr + row * hl + nrm * hw, ctr - row * hl + nrm * hw])
		var ok := true
		for q in quad:
			if depth(q) < 3.0 or _slope(q) > 22.0:
				ok = false
		if depth(ctr) < 3.0 or _slope(ctr) > 18.0:
			ok = false
		for o in out:
			if ctr.distance_to((o as Dictionary)["ctr"] as Vector2) < (hl + float((o as Dictionary)["hl"])) * 0.95:
				ok = false
		if ctr.distance_to(c) < rm * 0.9:
			ok = false
		if not ok:
			continue
		out.append({"ctr": ctr, "row": row, "hl": hl, "hw": hw, "quad": quad, "orchard": out.size() % 3 == 2})
	s["fields"] = out


## House slots along the streets (growth order: nearest the plaza first), ring slots for round villages, the civic spots.
static func _slots(s: Dictionary, rng: RandomNumberGenerator) -> void:
	var c: Vector2 = s["c"]
	var slots: Array = []
	var occ: Array = []
	var civ_dir: Vector2 = (s["axis"] as Vector2)
	var nrm0 := Vector2(-civ_dir.y, civ_dir.x)
	if bool(s["near_sea"]):
		nrm0 = -(s["cdir"] as Vector2)    # the church inland of the plaza
	elif bool(s["hill"]):
		nrm0 = s["up"]                     # on the high side
	var church_pos := c + nrm0 * 12.5 * K
	var tries := 0
	while tries < 6 and not (inside(s, church_pos, 1.0) and depth(church_pos) > 3.0):
		tries += 1
		church_pos = c + nrm0.rotated(float(tries) * 0.5 * (1.0 if tries % 2 == 0 else -1.0)) * (12.5 - float(tries) * 1.2) * K
	s["church"] = church_pos
	s["church_dir"] = (c - church_pos).normalized()
	occ.append([c, 3.4 * K])
	occ.append([church_pos, 7.5 * K])
	# the citadel: the highest ground in the outer half of the footprint
	var best := -1e9
	var fort_pos := Vector2.ZERO
	for i in 12:
		var a := TAU * float(i) / 12.0 + 0.2
		for f: float in [0.55, 0.72]:
			var q: Vector2 = c + Vector2(cos(a), sin(a)) * rad_at(s["rad"], a) * f
			if depth(q) < 6.0 or q.distance_to(church_pos) < 14.0 * K:
				continue
			if bool(s["near_sea"]) and (q - c).normalized().dot(s["cdir"]) > 0.6:
				continue
			var sc := _elev(q) - 0.3 * _slope(q) + rng.randf() * 1.5
			if sc > best:
				best = sc
				fort_pos = q
	s["fort"] = fort_pos
	if fort_pos != Vector2.ZERO:
		occ.append([fort_pos, 13.0 * K])
	# street slots
	var gstep := 6.4 * K
	var cand: Array = []
	var all_lines: Array = (s["streets"] as Array).duplicate()
	all_lines.append_array(s["ring_road"] as Array)
	for line in all_lines:
		var pl: PackedVector2Array = line
		var plen := 0.0
		for i in range(pl.size() - 1):
			plen += pl[i].distance_to(pl[i + 1])
		var t := gstep * 0.7
		while t < plen:
			var q := _along(pl, t)
			var q2 := _along(pl, minf(t + 2.0, plen))
			var q1 := _along(pl, maxf(t - 2.0, 0.0))
			var tv := (q2 - q1)
			if tv.length() > 0.01:
				tv = tv.normalized()
				var nv := Vector2(-tv.y, tv.x)
				for side in [-1.0, 1.0]:
					for rank in [0, 1]:
						var off: float = (3.2 + 2.2 + 0.3) * K * 0.92 + float(rank) * 6.4 * K * 0.92
						var pos: Vector2 = q + nv * side * off + tv * rng.randf_range(-0.6, 0.6) * K
						cand.append([pos, (-nv * side).rotated(rng.randf_range(-0.12, 0.12)), q.distance_to(c) + float(rank) * 5.0 * K + rng.randf() * 3.0 * K])
			t += gstep * rng.randf_range(0.92, 1.1)
	cand.sort_custom(func(a, b): return float(a[2]) < float(b[2]))
	for cd in cand:
		var pos: Vector2 = cd[0]
		if not inside(s, pos, 1.0) or depth(pos) < 3.5 or _slope(pos) > 40.0:
			continue
		var ok := true
		for o in occ:
			if pos.distance_to((o as Array)[0] as Vector2) < float((o as Array)[1]) + 3.0 * K:
				ok = false
				break
		if not ok:
			continue
		# keep the streets clear
		for line in all_lines:
			if _near_line(line, pos, 2.6 * K):
				ok = false
				break
		if not ok:
			continue
		occ.append([pos, 3.0 * K])
		slots.append([pos, cd[1], slots.size()])
		if slots.size() >= 40:
			break
	# infill: when the streets leave room, houses on the free ground facing the nearest street (or the plaza)
	var want := 30
	var guard := 0
	while slots.size() < want and guard < 260:
		guard += 1
		var a := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * rad_at(s["rad"], a) * 0.95
		var pos := c + Vector2(cos(a), sin(a)) * rr
		if not inside(s, pos, 1.0) or depth(pos) < 3.5 or _slope(pos) > 40.0 or rr < 5.0 * K:
			continue
		var ok := true
		for o in occ:
			if pos.distance_to((o as Array)[0] as Vector2) < float((o as Array)[1]) + 3.0 * K:
				ok = false
				break
		if not ok:
			continue
		var face := c - pos
		var nd := 1e9
		for line in all_lines:
			var pl: PackedVector2Array = line
			for i in range(pl.size() - 1):
				var cp := Geometry2D.get_closest_point_to_segment(pos, pl[i], pl[i + 1])
				var dd := cp.distance_to(pos)
				if dd < nd:
					nd = dd
					face = cp - pos
		if nd < 2.6 * K:
			continue
		occ.append([pos, 3.0 * K])
		slots.append([pos, face.normalized(), slots.size(), ])
	slots.sort_custom(func(a, b): return (a[0] as Vector2).distance_to(c) + (0.0 if int(a[2]) < 0 else 0.0) < (b[0] as Vector2).distance_to(c))
	for sl in slots:
		_hash_slot(sl)
	s["slots"] = slots
	# ring slots (huts, shacks): rings round the centre
	var ring: Array = []
	var rocc: Array = [[c, 6.0 * K]]
	var attempt := 0
	while ring.size() < 22 and attempt < 120:
		attempt += 1
		var ringi := 1 + ring.size() / 7
		var a := rng.randf() * TAU
		var rr := (7.0 + 6.0 * float(ringi) + rng.randf_range(-1.5, 1.5)) * K
		var pos := c + Vector2(cos(a), sin(a)) * rr
		if not inside(s, pos, 1.0) or depth(pos) < 3.5 or _slope(pos) > 40.0:
			continue
		var ok := true
		for o in rocc:
			if pos.distance_to((o as Array)[0] as Vector2) < float((o as Array)[1]) + 1.0:
				ok = false
				break
		if not ok:
			continue
		rocc.append([pos, 4.4 * K])
		ring.append([pos, (c - pos).normalized().rotated(rng.randf_range(-0.5, 0.5)), ring.size()])
	ring.sort_custom(func(a, b): return (a[0] as Vector2).distance_to(c) < (b[0] as Vector2).distance_to(c))
	for rl in ring:
		_hash_slot(rl)
	s["ring"] = ring
	s["occ"] = occ


static func _near_line(line: PackedVector2Array, p: Vector2, d: float) -> bool:
	for i in range(line.size() - 1):
		var cp := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
		if cp.distance_to(p) < d:
			return true
	return false


# ------------------------------------------------------------------ the tree clearing (for landscape.gd)

## True when a map tree at p is inside the cleared ground of site s (footprint + margin, or a field).
static func clears(s: Dictionary, p: Vector2) -> bool:
	var d: Vector2 = p - (s["c"] as Vector2)
	var l := d.length()
	if l > float(s["clear_r"]) + 40.0:
		return false
	if l <= rad_at(s["rad"], atan2(d.y, d.x)) * 1.16 + 5.0:
		return true
	for f in s["fields"]:
		var fd: Dictionary = f
		if p.distance_to(fd["ctr"] as Vector2) < (float(fd["hl"]) + 6.0) * 1.2 and Geometry2D.is_point_in_polygon(p, fd["quad"]):
			return true
	return false


## True for a tree in the ring just outside the cleared ground (drawn with the town, sorted with its pieces).
static func in_ring(s: Dictionary, p: Vector2) -> bool:
	var d: Vector2 = p - (s["c"] as Vector2)
	var l := d.length()
	return l <= rad_at(s["rad"], atan2(d.y, d.x)) * 1.16 + 5.0 + 30.0


# ------------------------------------------------------------------ the plan the state shows

## What of the state a town shows: level, walls, harbour, shipyard and market levels, a recent sack (1 fresh, 2, 3
## fading, 0 none), the besieging faction (-1 none), the style. The plan cache key and the layer's signature.
static func facts(st: Dictionary, r: int) -> Dictionary:
	return _shown(st, r, CTown.facts(st, r))


## The harbour the map draws for the Rome pack (view only: CTown.facts, and so the battle plan, the rules and the pins, keep Rome's
## ports as before). A port by the grid (CFleet.harbour) of a Roman town shows its harbour, and its shipyard level when in sight.
static func _shown(st: Dictionary, r: int, f: Dictionary) -> Dictionary:
	if CData.pack == "west" or not CData.ships_on() or CFleet.harbour(r) < 0 or str(f["style"]) != "roman":
		return f
	var g := f.duplicate()
	g["port"] = true
	var dark: bool = FogView.on and r < FogView.rvis.size() and FogView.rvis[r] == 0
	if not dark:
		g["yard"] = CState.building(st, r, CData.SHIPYARD)
	return g


static func sig(st: Dictionary, r: int, known: Dictionary = {}) -> String:
	var f := _shown(st, r, known) if not known.is_empty() else facts(st, r)
	return "%d_%d_%s_%d_%d_%d_%d_%d" % [f["lvl"], f["walls"], f["style"], 1 if f["port"] else 0, f["yard"], f["market"], f["sack"], f["siege"]]


## `known`: the facts to show instead of the state's (a remembered town out of sight, FogView.town_facts).
static func plan(st: Dictionary, r: int, grid: bool, known: Dictionary = {}) -> Dictionary:
	var f := _shown(st, r, known) if not known.is_empty() else facts(st, r)
	var key := "%d_%s_%d" % [r, sig(st, r, known), 1 if grid else 0]
	_sync()
	if _plans.has(key):
		return _plans[key]
	var s := site(r, grid)
	var p := _build(s, r, f)
	_plans[key] = p
	return p


static func _item(items: Array, pos: Vector2, name: String, yaw: int) -> bool:
	items.append([pos, name, yaw])
	return true


static func _build(s: Dictionary, r: int, f: Dictionary) -> Dictionary:
	var lvl: int = f["lvl"]
	var walls: int = f["walls"]
	var style: String = f["style"]
	var port: bool = f["port"]
	var yard_lvl: int = f["yard"]
	var yard := yard_lvl > 0
	var rkey := str(CData.REGIONS[r]["key"])
	var lms: Array = CTown.LM.get(rkey, []) as Array
	var c: Vector2 = s["c"]
	var sc: float = float(CTown.LVL_S[lvl]) / 1000.0
	if style == "maya" or style == "native" or style == "haven":
		sc *= float(CTown.STYLE_S) / 1000.0
	var items: Array = []
	var wrings: Array = []      # the wall rings (town_ring.gd): the curtain, a sea wall, the star forts
	var hidden: Array = []      # positions of fort pieces a star ring stands for (kept as items: occupancy, the battle's agreement)
	var paint_shadows: Array = []
	var streets_out: Array = []
	var cd: Vector2 = s["cdir"]
	var harbour := port and bool(s["near_sea"]) and (s["shore"] as Array).size() >= 3
	var wet_native := (style == "native" or style == "maya") and bool(s["near_sea"])
	# streets inside the (level) footprint
	for line in s["streets"]:
		var pl: PackedVector2Array = line
		var cut := PackedVector2Array()
		for q in pl:
			if inside(s, q, sc):
				cut.append(q)
			else:
				break
		if cut.size() >= 2:
			streets_out.append(cut)
	if lvl >= 1 and (style == "town" or style == "roman"):
		for line in s["ring_road"]:
			var pl2: PackedVector2Array = line
			var cut2 := PackedVector2Array()
			for q in pl2:
				if inside(s, q, sc * 1.02):
					cut2.append(q)
				elif cut2.size() >= 2:
					streets_out.append(cut2)
					cut2 = PackedVector2Array()
			if cut2.size() >= 2:
				streets_out.append(cut2)
	var ring_style := style == "native" or style == "maya" or style == "haven"
	# the centre and civic pieces
	var church_pos: Vector2 = s["church"]
	var cdirv: Vector2 = s["church_dir"]
	match style:
		"town":
			var cname := "chapel" if lvl == 0 else ("church" if lvl == 1 else "cathedral")
			if rkey == "santo_domingo" and lvl >= 1:
				cname = "cathedral"
			elif rkey == "merida" and lvl >= 1:
				cname = "twin_cathedral"
			if inside(s, church_pos, maxf(sc, 0.75)) or lvl == 0:
				_item(items, church_pos, cname, _yaw4(yaw_facing(cdirv)))
			_item(items, c, "well" if lvl == 0 else "fountain", 0)
			if lvl == 2:
				var mp := c + Vector2(-cdirv.y, cdirv.x) * 12.0 * K + cdirv * 3.0 * K
				if inside(s, mp, 1.0) and depth(mp) > 4.0 and mp.distance_to(church_pos) > 9.0 * K:
					_item(items, mp, "mansion", yaw_facing(-Vector2(-cdirv.y, cdirv.x) + cdirv * 0.5))
			var fp: Vector2 = s["fort"]
			if lvl == 2 and fp != Vector2.ZERO and fp.distance_to(church_pos) > 14.0 * K and not _lm_on(lms, "high", f):
				if _item(items, fp, "fort", 0) and CData.pack == "west":
					_star(s, items, wrings, hidden, fp, 1.0)
		"roman":
			var tn := "shrine" if lvl == 0 else "temple"
			if rkey == "latium" and lvl >= 1:
				tn = "capitol"
			_item(items, church_pos, tn, _yaw4(yaw_facing(cdirv)) if tn != "shrine" else 0)
			_item(items, c, "fountain" if lvl > 0 else "well", 0)
			if lvl == 2:
				var bp := c + Vector2(-cdirv.y, cdirv.x) * 14.0 * K
				if inside(s, bp, 1.0) and depth(bp) > 4.0:
					_item(items, bp, "basilica", _yaw4(yaw_facing(Vector2(cdirv.y, -cdirv.x))))
				var fp2: Vector2 = s["fort"]
				if fp2 != Vector2.ZERO and fp2.distance_to(church_pos) > 14.0 * K and not _lm_on(lms, "high", f):
					_item(items, fp2, "tower_rome", 0)
		"maya":
			_item(items, c, "itza_temple" if rkey == "tayasal" else "maya_pyramid", 0)
			# stone temple platforms on the plaza's sides
			var px_n := 0
			for k in 6:
				if px_n >= (lvl + 1) / 2 + (1 if lvl == 2 else 0):
					break
				var pa := (s["axis"] as Vector2).angle() + PI * (0.5 if k % 2 == 0 else -0.5) + float(k / 2) * 0.9 * (1.0 if k % 2 == 0 else -1.0)
				var pq := c + Vector2(cos(pa), sin(pa)) * 20.0 * K
				if inside(s, pq, 1.0) and depth(pq) > 4.0 and _free(items, pq, 8.0 * K):
					_item(items, pq, "maya_platform", _yaw4(yaw_facing((c - pq).normalized())))
					px_n += 1
			for k in 3:
				var a := TAU * float(k) / 3.0 + 0.6
				var q := c + Vector2(cos(a), sin(a)) * 17.0 * K
				if inside(s, q, 1.0) and depth(q) > 4.0:
					_item(items, q, "stela", 0)
		"native":
			# the council house (longhouse, lvl 0 a big hut), the totem, drying racks round the fire
			if lvl >= 1:
				_item(items, c, "longhouse", yaw_along(s["axis"]))
				_item(items, c + Vector2(0.0, 8.0) * K, "totem", 0)
			else:
				_item(items, c, "hut_big", 0)
				_item(items, c + Vector2(5.5, 4.0) * K, "totem", 0)
			for k in (1 if lvl == 0 else 3):
				var ra := (s["axis"] as Vector2).angle() + 2.4 + float(k) * 1.7
				var rq := c + Vector2(cos(ra), sin(ra)) * (10.0 + float(k) * 2.0) * K
				if inside(s, rq, 1.0) and depth(rq) > 3.0 and _free(items, rq, 3.0 * K):
					_item(items, rq, "rack", yaw_along(Vector2(cos(ra + 1.57), sin(ra + 1.57))))
		"haven":
			var fl := c + Vector2(4.0, 2.0) * K
			_item(items, fl, "flagpole", 0)
			var fp3: Vector2 = s["fort"]
			if lvl >= 1 and fp3 != Vector2.ZERO and not _lm_on(lms, "high", f):
				_item(items, fp3, "skull_rock", 0)
	# landmarks (before the houses: they keep clear of them) and the harbour's first fort
	var wall_items: Array = []
	_landmarks(s, f, lms, items, wall_items, wrings, hidden)
	# houses
	var n_houses := 0
	match style:
		"town": n_houses = [8, 16, 28][lvl]
		"roman": n_houses = [9, 16, 26][lvl]
		"native": n_houses = [11, 17, 22][lvl]
		"maya": n_houses = [7, 11, 14][lvl]
		"haven": n_houses = [7, 11, 15][lvl]
	var placed := 0
	var slots: Array = (s["ring"] if ring_style else s["slots"]) as Array
	for sl in slots:
		if placed >= n_houses:
			break
		var pos: Vector2 = sl[0]
		if not inside(s, pos, sc):
			continue
		if style == "maya" and pos.distance_to(c) < 14.0 * K:
			continue
		var ok := true
		for o in items:
			var oo: Array = o
			var pd: Array = pd_of(str(oo[1]))
			if pos.distance_to(oo[0] as Vector2) < (float(pd[0]) + 2.6) * K:
				ok = false
				break
		if not ok:
			continue
		var nm := _house_name(style, int(sl[3]), lvl, s)
		if int(f["sack"]) > 0 and _burnable(nm) and _burns(int(sl[4]), int(f["sack"])):
			nm = "burnt"
		_item(items, pos, nm, yaw_facing(sl[1] as Vector2))
		placed += 1
	# the harbour
	var water := Vector2.ZERO
	var quay_line := PackedVector2Array()
	if harbour:
		var kit: Dictionary = HARBOUR_KIT["west" if CData.pack == "west" else "rome"]
		var ancient := CData.pack != "west"
		var shore: Array = s["shore"]
		# quays along the shore (the middle of it), a pier or two, warehouses behind
		var n := shore.size()
		var mid := n / 2
		var q_from := maxi(0, mid - 3)
		var q_to := mini(n - 1, mid + 3)
		for i in range(q_from, q_to + 1):
			var sp: Vector2 = (shore[i] as Array)[0]
			var nv: Vector2 = (shore[i] as Array)[1]
			var qp := sp - nv * 2.2 * K
			if style == "haven" or style == "native" or style == "maya":
				continue
			if depth(qp) < 0.8:
				continue
			quay_line.append(qp)
			if i % 1 == 0:
				_item(items, qp, str(kit["quay"]), yaw_facing(nv))
		var nsel := (shore[mid] as Array)
		water = _find_water(nsel[0] as Vector2, nsel[1] as Vector2)
		if style == "town" or style == "roman":
			var pi1 := clampi(mid + 4, 0, n - 1)
			var psp: Vector2 = (shore[pi1] as Array)[0]
			var pnv: Vector2 = (shore[pi1] as Array)[1]
			if pi1 != mid and depth(psp - pnv * 1.2 * K) > 0.5:
				_item(items, psp - pnv * 1.2 * K, str(kit["pier"]), yaw_facing(pnv))
			if lvl >= 1:
				var pi2 := clampi(mid - 4, 0, n - 1)
				var ssp: Vector2 = (shore[pi2] as Array)[0]
				var snv: Vector2 = (shore[pi2] as Array)[1]
				if pi2 != mid and depth(ssp - snv * 1.2 * K) > 0.5 and lvl >= 1:
					_item(items, ssp - snv * 1.2 * K, str(kit["pier"]), yaw_facing(snv))
			# warehouses behind the quay
			var wn := (1 if lvl == 0 else (2 if lvl == 1 else 3)) + (1 if int(f["market"]) >= 2 else 0)
			for k in wn:
				var wi := clampi(mid + (k - wn / 2) * 3 - (1 if wn % 2 == 0 else 0), 0, n - 1)
				var wsp: Vector2 = (shore[wi] as Array)[0]
				var wnv: Vector2 = (shore[wi] as Array)[1]
				var wp := wsp - wnv * 9.5 * K
				if depth(wp) > 3.0 and inside(s, wp, 1.15) and _free(items, wp, 6.5 * K):
					_item(items, wp, str(kit["warehouse"]), yaw_facing(wnv))
			# the lighthouse on the point: the most seaward shore sample
			if lvl >= (2 if ancient else 1) and not _lm_lighthouse(lms, f):
				var bi := -1
				var bs := -1e9
				for i in n:
					var sp2: Vector2 = (shore[i] as Array)[0]
					var sc2 := (sp2 - c).dot(cd) + 0.35 * absf(float(int((shore[i] as Array)[2])))
					if i < mid - 5 or i > mid + 5:
						continue
					if sc2 > bs:
						bs = sc2
						bi = i
				if bi >= 0:
					var lsp: Vector2 = (shore[bi] as Array)[0]
					var lnv: Vector2 = (shore[bi] as Array)[1]
					var lp := lsp - lnv * 3.4 * K
					if depth(lp) > 1.5 and _free(items, lp, 5.0 * K):
						_item(items, lp, str(kit["light"]), 0)
		if yard and ancient:
			_ancient_yard(items, shore, mid, yard_lvl, kit)
		elif yard:
			var yi := clampi(mid - 6, 0, n - 1)
			var ysp: Vector2 = (shore[yi] as Array)[0]
			var ynv: Vector2 = (shore[yi] as Array)[1]
			var yp := ysp - ynv * 5.5 * K
			if depth(yp) > 2.0:
				_item(items, yp, "slipway", yaw_facing(ynv))
			var sp3 := yp - ynv * 10.0 * K + Vector2(-ynv.y, ynv.x) * 6.5 * K
			if depth(sp3) > 2.0 and _free(items, sp3, 6.0 * K):
				_item(items, sp3, "shed", yaw_facing(ynv))
			var cp3 := yp + Vector2(-ynv.y, ynv.x) * -7.0 * K - ynv * 2.0 * K
			if depth(cp3) > 2.0 and _free(items, cp3, 3.0 * K):
				_item(items, cp3, "crane", 0)
			if yard_lvl >= 2:   # a second slipway on the other side of the quay, a hull on the stocks
				var yi2 := clampi(mid + 6, 0, n - 1)
				var ysp2: Vector2 = (shore[yi2] as Array)[0]
				var ynv2: Vector2 = (shore[yi2] as Array)[1]
				var yp2 := ysp2 - ynv2 * 5.5 * K
				if depth(yp2) > 2.0 and yp2.distance_to(yp) > 10.0 * K and _free(items, yp2, 7.0 * K):
					_item(items, yp2, "slipway", yaw_facing(ynv2))
					if yard_lvl >= 3:
						var cp4 := yp2 + Vector2(-ynv2.y, ynv2.x) * 7.0 * K - ynv2 * 2.0 * K
						if depth(cp4) > 2.0 and _free(items, cp4, 3.0 * K):
							_item(items, cp4, "crane", 0)
			if yard_lvl >= 3:   # a second shed behind the first
				var sp5 := yp - ynv * 17.0 * K + Vector2(-ynv.y, ynv.x) * 1.0 * K
				if depth(sp5) > 2.0 and inside(s, sp5, 1.3) and _free(items, sp5, 6.0 * K):
					_item(items, sp5, "shed", yaw_facing(ynv))
		# beached boats on the shore beside the quay
		for k in (1 if lvl == 0 else 2):
			var bi2 := clampi(mid + (-6 if k == 0 else 6), 0, n - 1)
			var bsp: Vector2 = (shore[bi2] as Array)[0]
			var bnv: Vector2 = (shore[bi2] as Array)[1]
			var bp := bsp - bnv * 1.4 * K
			var bn: String = str(kit["boat"]) if style == "town" or style == "roman" else "canoe"
			if depth(bp) > 0.6 and _free(items, bp, 3.0 * K):
				_item(items, bp, bn, (yaw_facing(bnv) + k * 3) & 7)
	elif wet_native or style == "haven" or style == "maya" or style == "native":
		# a lake or beach beside the village: canoes pulled up
		if bool(s["near_sea"]) and (s["shore"] as Array).size() >= 3:
			var shore2: Array = s["shore"]
			var n2 := shore2.size()
			if style == "native":   # stilt houses over the shallows at the water's edge (Miskito)
				for k in (2 if lvl == 0 else 4):
					var si := clampi(n2 / 2 + (k - 2) * 2 + (1 if k >= 2 else 0), 0, n2 - 1)
					var ssp2: Vector2 = (shore2[si] as Array)[0]
					var snv2: Vector2 = (shore2[si] as Array)[1]
					var stp := ssp2 - snv2 * 3.4 * K
					if depth(stp) > 0.6 and inside(s, stp, 1.05) and _free(items, stp, 4.0 * K):
						_item(items, stp, "stilt_house", yaw_facing(snv2))
			for k in (2 if style != "native" else 3):
				var bi3 := clampi(n2 / 2 + (-2 if k == 0 else 3), 0, n2 - 1)
				var bsp2: Vector2 = (shore2[bi3] as Array)[0]
				var bnv2: Vector2 = (shore2[bi3] as Array)[1]
				var bp2 := bsp2 - bnv2 * 1.4 * K
				if depth(bp2) > 0.6 and _free(items, bp2, 3.0 * K):
					_item(items, bp2, "canoe", yaw_facing(bnv2 + Vector2(-bnv2.y, bnv2.x) * 0.4))
			if style == "haven":
				var hi := n2 / 2 + 3
				var hsp: Vector2 = (shore2[clampi(hi, 0, n2 - 1)] as Array)[0]
				var hnv: Vector2 = (shore2[clampi(hi, 0, n2 - 1)] as Array)[1]
				var hp := hsp - hnv * 5.0 * K
				if depth(hp) > 2.0 and _free(items, hp, 6.0 * K):
					_item(items, hp, "hullframe", yaw_facing(Vector2(-hnv.y, hnv.x)))
				var pp := (shore2[n2 / 2] as Array)[0] as Vector2
				var pn: Vector2 = (shore2[n2 / 2] as Array)[1]
				if depth(pp - pn * 1.2 * K) > 0.5:
					_item(items, pp - pn * 1.2 * K, "pier", yaw_facing(pn))
	if water == Vector2.ZERO and (port or style == "haven") and bool(s["near_sea"]) and (s["shore"] as Array).size() > 0:
		var sh0: Array = (s["shore"] as Array)[(s["shore"] as Array).size() / 2]
		water = _find_water(sh0[0] as Vector2, sh0[1] as Vector2)
	# the walls
	if walls > 0:
		_walls(s, sc, walls, style, port and harbour, items, wall_items, rkey, wrings)
	var moored: Array = []
	if MOORED_SHIPS and harbour and port:
		moored = _moored(s, f, lvl, water)
	if int(f["siege"]) >= 0:
		_siege_camp(s, f, items)
	# palms along the shore, orchard trees on the fields, a few broadleaf trees on the edge
	var fields: Array = s["fields"]
	var n_f := 1 + lvl + (1 if lvl == 2 else 0)
	if style == "haven":
		n_f = 0
	if style == "native" or style == "maya":
		n_f = 2 + lvl
	var fields_out: Array = []
	for i in mini(n_f, fields.size()):
		fields_out.append(fields[i])
	for fd in s["fields"]:
		var fdd: Dictionary = fd
		var idx := (s["fields"] as Array).find(fd)
		if bool(fdd["orchard"]) and idx < n_f and style != "native" and style != "maya" and style != "haven":
			var ctr: Vector2 = fdd["ctr"]
			var row: Vector2 = fdd["row"]
			var nrm := Vector2(-row.y, row.x)
			var hl: float = fdd["hl"]
			var hw: float = fdd["hw"]
			var cols := 4
			var rows := 3
			for i in cols:
				for j in rows:
					var tp := ctr + row * (float(i) - float(cols - 1) * 0.5) * hl * 0.5 + nrm * (float(j) - float(rows - 1) * 0.5) * hw * 0.62
					_item(items, tp, "orange", 0)
	var trng := _seed_rng(r, 11)
	var tropic := style != "roman"
	for k in 14:
		var a := trng.randf() * TAU
		var rr := rad_at(s["rad"], a) * sc * trng.randf_range(0.55, 0.98)
		var q := c + Vector2(cos(a), sin(a)) * rr
		if not inside(s, q, sc) or depth(q) < 2.5 or not _free(items, q, 2.8 * K):
			continue
		for st2 in s["streets"]:
			if _near_line(st2, q, 3.0 * K):
				q = Vector2.ZERO
				break
		if q == Vector2.ZERO:
			continue
		var tname := "palm_a" if (tropic and k % 3 == 0) else ("palm_b" if (tropic and k % 3 == 1) else ("tree_b1" if k % 2 == 0 else "tree_b2"))
		_item(items, q, tname, 0)
	# size on screen (world px): width and the height above the anchor of the tallest piece
	var half_w := 14.0
	var top := 18.0
	var bottom := 12.0
	var tab: Dictionary = Atlas.SETS["small"]
	for it in items:
		var ii: Array = it
		if str(ii[1]) == "ulua" or str(ii[1]).begins_with("camp_"):
			continue
		var d2 := (ii[0] as Vector2) - c
		half_w = maxf(half_w, absf(d2.x) + 5.0 * K)
		var sk := sprite(tab, str(ii[1]), int(ii[2]))
		var hpx := 6.0 * K
		if sk != "":
			var te: Array = tab[sk]
			hpx = float(te[5]) / float(te[6]) * K
			half_w = maxf(half_w, absf(d2.x) + float(te[2]) * 0.5 / float(te[6]) * K)
		top = maxf(top, -d2.y + hpx)
		bottom = maxf(bottom, d2.y + 3.0 * K)
	for m in moored:
		items.append(m)
	items.sort_custom(func(a, b): return (a[0] as Vector2).y < (b[0] as Vector2).y)
	for it in items:
		var ii2: Array = it
		var nm3: String = ii2[1]
		var pd3: Array = pd_of(nm3)
		if pd3.is_empty():
			continue
		if nm3 == "ulua" or nm3.begins_with("ship_") or hidden.has(ii2[0]):
			continue
		if float(pd3[3]) >= 5.0 and not nm3.begins_with("quay") and not nm3.begins_with("pier") and not nm3.begins_with("slipway"):
			paint_shadows.append([ii2[0], nm3, ii2[2]])
	return {"c": c, "items": items, "walls": wall_items, "streets": streets_out, "fields": fields_out, "sc": sc,
		"quay": quay_line, "water": water, "harbour": harbour, "half_w": half_w, "top": top, "bottom": bottom,
		"shadows": paint_shadows, "style": style, "lvl": lvl, "ring": ring_style, "wrings": wrings, "hidden": hidden}


## The Rome pack's shipyard along the shore: ship sheds (neosoikoi) on their slipways, one slip at yard level 1, two at 2, a row of
## three at 3, a shed behind each, a hull on the stocks from level 2. No crane (the ancients hauled by hand and windlass).
static func _ancient_yard(items: Array, shore: Array, mid: int, yard_lvl: int, kit: Dictionary) -> void:
	var n := shore.size()
	var slips: Array = []
	for k in mini(yard_lvl, 3):
		# the first free place along the shore, the far ends first (the middle is the quay and the fleet's water)
		var done := false
		for off in [-6, 6, -4, 4, -2, 2, 0, -5, 5, -3, 3, -1, 1, -7, 7]:
			var yi := clampi(mid + int(off), 0, n - 1)
			var ysp: Vector2 = (shore[yi] as Array)[0]
			var ynv: Vector2 = (shore[yi] as Array)[1]
			var yp := ysp - ynv * 5.5 * K
			if depth(yp) <= 0.8:
				continue
			var clash := false
			for o in slips:
				if yp.distance_to((o as Array)[0] as Vector2) <= 10.0 * K:
					clash = true
			if clash or not _free(items, yp, 2.5 * K):
				continue
			_item(items, yp, str(kit["slip"]), yaw_facing(ynv))
			slips.append([yp, ynv])
			done = true
			# the ship shed behind the slip, to one side, then the other
			for d in [[10.0, 6.5], [10.0, -6.5], [13.0, 0.0]]:
				var sp3 := yp - ynv * float((d as Array)[0]) * K + Vector2(-ynv.y, ynv.x) * float((d as Array)[1]) * K
				if depth(sp3) > 1.0 and _free(items, sp3, 4.0 * K):
					_item(items, sp3, str(kit["shed"]), yaw_facing(ynv))
					break
			if k >= 1 and str(kit["hull"]) != "":
				_item(items, yp - ynv * 1.0 * K, str(kit["hull"]), yaw_facing(Vector2(-ynv.y, ynv.x)))
			break
		if not done:
			break


static func _yaw4(k: int) -> int:
	return (int(round(float(k) * 0.5)) * 2) & 7


static func _free(items: Array, p: Vector2, rad: float) -> bool:
	for o in items:
		var oo: Array = o
		var pd: Array = pd_of(str(oo[1]))
		if p.distance_to(oo[0] as Vector2) < rad + float(pd[0]) * K * 0.6:
			return false
	return true



# ------------------------------------------------------------------ landmarks, a sack, a siege, moored ships

static func _lm_ok(lm: Dictionary, f: Dictionary) -> bool:
	if int(lm.get("wl", 0)) > int(f["walls"]) or int(lm.get("lv", 0)) > int(f["lvl"]):
		return false
	return not (bool(lm.get("haven", false)) and str(f["style"]) != "haven")


static func _lm_on(lms: Array, at: String, f: Dictionary) -> bool:
	for lm in lms:
		if str((lm as Dictionary).get("at", "")) == at and _lm_ok(lm, f):
			return true
	return false


## A landmark is this town's harbour fort (the generic harbour fort stays away).
static func _lm_fort(lms: Array, f: Dictionary) -> bool:
	for lm in lms:
		if bool((lm as Dictionary).get("fort", false)) and _lm_ok(lm, f):
			return true
	return false


static func _lm_lighthouse(lms: Array, f: Dictionary) -> bool:
	for lm in lms:
		var pn := str((lm as Dictionary)["p"])
		if (pn == "morro" or pn == "morro_sj") and _lm_ok(lm, f):
			return true
	return false


static func _burnable(nm: String) -> bool:
	return nm.begins_with("house") or nm.begins_with("adobe") or nm == "roman_house" or nm == "hovel" or nm == "hut" or nm == "palapa" or nm == "maya_house" or nm.begins_with("shack")


## Which houses a sack burnt (deterministic from the position; a fresher sack burns more).
static func _burns(burn: int, sack: int) -> bool:
	var frac: int = [0, 55, 30, 12][clampi(sack, 0, 3)]
	return burn < frac


## A slot [pos, facing, idx] gets its colour / type hash and its sack hash (from the position and the fill
## index: baked as integers in the shared plan, CTown site "lots").
static func _hash_slot(sl: Array) -> void:
	var pos: Vector2 = sl[0]
	sl.append(absi(int(pos.x * 7.0 + pos.y * 13.0) + int(sl[2]) * 31))
	sl.append(absi(int(pos.x * 13.0 + pos.y * 7.0)) % 100)


## The harbour mouth: the shore sample at the more seaward end of the shore (which 0) or the other end (1), the
## point `inset` metres inland of it (moved inland until on land) and the unit normal to the sea; [] without a shore.
static func _mouth(s: Dictionary, which: int, inset: float) -> Array:
	var shore: Array = s["shore"]
	var n := shore.size()
	if n < 3 or not bool(s["near_sea"]):
		return []
	var c: Vector2 = s["c"]
	var cd: Vector2 = s["cdir"]
	var sa := (((shore[0] as Array)[0] as Vector2) - c).dot(cd)
	var sb := (((shore[n - 1] as Array)[0] as Vector2) - c).dot(cd)
	var far_end := 0 if sa > sb else n - 1
	var i := far_end if which == 0 else (n - 1 - far_end)
	var e: Array = shore[i]
	var nv: Vector2 = e[1]
	var pos: Vector2 = (e[0] as Vector2) - nv * inset * K
	var guard := 0
	while depth(pos) < 3.0 and guard < 8:
		pos -= nv * K
		guard += 1
	return [pos, nv]


## Put a piece at pos when it fits (kept off the items already there); tries a few nudges away from the town's
## centre. Returns whether it stands.
static func _put(s: Dictionary, items: Array, pos: Vector2, name: String, yaw: int, sea: bool = false) -> bool:
	var pd: Array = pd_of(name)
	var rad := float(pd[0]) * K * 0.55
	var c: Vector2 = s["c"]
	var away := (pos - c).normalized() if pos.distance_to(c) > 1.0 else Vector2.RIGHT
	for k in 6:
		var q := pos + away * float(k) * 2.5 * K * (1.0 if k % 2 == 0 else -0.5)
		if not sea and depth(q) < 1.5:
			continue
		if _free(items, q, rad):
			_item(items, q, name, yaw)
			return true
	return false


static func _landmarks(s: Dictionary, f: Dictionary, lms: Array, items: Array, wall_out: Array, wrings: Array, hidden: Array) -> void:
	var c: Vector2 = s["c"]
	var shore: Array = s["shore"]
	var have_shore := bool(s["near_sea"]) and shore.size() >= 3
	var cd: Vector2 = s["cdir"]
	var mid := shore.size() / 2
	var placed_fort := false
	for lm in lms:
		var d: Dictionary = lm
		if not _lm_ok(d, f):
			continue
		var pn := str(d["p"])
		var at := str(d.get("at", ""))
		if pn == "seawall":
			if have_shore:
				_sea_wall(s, items, wall_out, wrings)
				placed_fort = true
			continue
		match at:
			"mouth0", "mouth1":
				var m := _mouth(s, 0 if at == "mouth0" else 1, float(d.get("in", 40)) / 10.0)
				if not m.is_empty():
					var nv: Vector2 = m[1]
					if _put(s, items, m[0], pn, yaw_facing(-nv) if str(d.get("face", "")) == "land" else 0):
						placed_fort = placed_fort or bool(d.get("fort", false))
						if pn == "harbour_fort" and CData.pack == "west":
							_star(s, items, wrings, hidden, (items[items.size() - 1] as Array)[0], 0.74)
			"high":
				var hp: Vector2 = s["fort"]
				if hp != Vector2.ZERO:
					_put(s, items, hp, pn, 0)
			"offshore":
				if have_shore:
					var ei := clampi(shore.size() - 2, 0, shore.size() - 1)
					var sp: Vector2 = (shore[ei] as Array)[0]
					var nv2: Vector2 = (shore[ei] as Array)[1]
					for dist: float in [24.0, 30.0, 19.0, 36.0]:
						var q := sp + nv2 * dist * K
						if depth(q) < -1.5 and depth(q + nv2 * 8.0 * K) < -1.0 and depth(q + Vector2(-nv2.y, nv2.x) * 8.0 * K) < -1.0:
							_item(items, q, pn, 0)
							placed_fort = true
							break
			"plaza_sea":
				if have_shore:
					var dd := minf(13.0 * K, float(s["cdist"]) * 0.45)
					var q2 := c + cd * dd
					if depth(q2) > 2.5:
						_put(s, items, q2, pn, yaw_facing(c - q2))
			"waterfront":
				if have_shore:
					var want := int(d.get("n", 3)) + 2 * int(f["lvl"])
					var cnt := 0
					for off in [0, -2, 2, -4, 4, -6, 6, -1, 1, -3, 3]:
						if cnt >= want:
							break
						var wi := clampi(mid + int(off), 0, shore.size() - 1)
						var wsp: Vector2 = (shore[wi] as Array)[0]
						var wnv: Vector2 = (shore[wi] as Array)[1]
						if _put(s, items, wsp - wnv * 12.5 * K, pn, yaw_facing(wnv)):
							cnt += 1
			"beach":
				if have_shore:
					var want2 := int(d.get("n", 2))
					var cnt2 := 0
					for off2 in [-5, 5, -3, 3]:
						if cnt2 >= want2:
							break
						var bi := clampi(mid + int(off2), 0, shore.size() - 1)
						var bsp: Vector2 = (shore[bi] as Array)[0]
						var bnv: Vector2 = (shore[bi] as Array)[1]
						if _put(s, items, bsp - bnv * 3.6 * K, pn, yaw_facing(Vector2(-bnv.y, bnv.x))):
							cnt2 += 1
			"cothon":
				var cp: Vector2 = c + Vector2(0.0, 6.0 * K)
				if have_shore:
					var csp: Vector2 = (shore[mid] as Array)[0]
					var cnv: Vector2 = (shore[mid] as Array)[1]
					cp = csp - cnv * 16.0 * K
				if depth(cp) > 3.0:
					_put(s, items, cp, pn, 0)
	# every West port's first fort: a harbour fort on the headland, unless a landmark is the fort
	if str(f["style"]) == "town" and CData.pack == "west" and bool(f["port"]) and int(f["walls"]) >= 1 and not placed_fort and have_shore:
		var m2 := _mouth(s, 0, 3.0)
		if not m2.is_empty() and _put(s, items, m2[0], "harbour_fort", 0):
			_star(s, items, wrings, hidden, (items[items.size() - 1] as Array)[0], 0.74)


## Cartagena's long sea walls: a mitred bastioned ring along the shore (its outside to the sea) with a baluarte every
## fourth shore point (those stay sprites; the ring stops at them) and a gap at the quay.
static func _sea_wall(s: Dictionary, items: Array, out: Array, wrings: Array) -> void:
	var shore: Array = s["shore"]
	var n := shore.size()
	var mid := n / 2
	var circles: Array = []
	var runs: Array = []
	var cur := PackedVector2Array()
	var sea_dir := Vector2.ZERO
	for i in n:
		var skip := absi(i - mid) <= 3
		var sp: Vector2 = (shore[i] as Array)[0]
		var nv: Vector2 = (shore[i] as Array)[1]
		var pos := sp - nv * 2.0 * K
		if not skip and depth(pos) < 0.8:
			skip = true
		if skip:
			if cur.size() >= 2:
				runs.append(cur)
			cur = PackedVector2Array()
			continue
		cur.append(pos)
		sea_dir += nv
		if i % 4 == 1:
			var bp := sp - nv * 2.6 * K
			var bit: Array = [bp, "baluarte", yaw_facing(nv)]
			items.append(bit)
			out.append(bit)
			circles.append([bp, 3.6 * K])
	if cur.size() >= 2:
		runs.append(cur)
	var fin: Array = []
	for r in runs:
		var pl: PackedVector2Array = r
		# the outside is to the sea: reverse a run that travels the other way (the outside is on the left of (d.y, -d.x))
		var side := 0.0
		for e in pl.size() - 1:
			side += TownRing.out_normal(pl[e], pl[e + 1]).dot(sea_dir)
		if side < 0.0:
			pl.reverse()
		fin.append_array(TownRing.clip_runs(pl, false, circles))
	if not fin.is_empty():
		wrings.append({"kind": "bast", "runs": fin, "seed": 5})


## A bastioned star trace (the battle's four-bastion "fuerza" trace, scaled to `sc`, its gate towards the town) at pos:
## the chart's citadel and harbour fort. The ring walks the trace's inside by half its thickness, with an opening at
## the gate; the piece the plan placed there stays in the items (collision, the battle's agreement) and is not drawn;
## the owner's flag stands in the parade (a camp flag: the civic-piece test reads flagpoles).
static func _star(s: Dictionary, items: Array, wrings: Array, hidden: Array, pos: Vector2, sc: float) -> void:
	hidden.append(pos)
	var c: Vector2 = s["c"]
	var towards := (c - pos)
	if towards.length() < 1.0:
		towards = Vector2(0.0, 1.0)
	towards = towards.normalized()
	var th := atan2(towards.y, towards.x) + PI * 0.5   # the trace's gate faces -y
	var trace: Dictionary = FortTraces.T["fuerza"]
	var v: Array = trace["v"]
	var loop := PackedVector2Array()
	for i in v.size() / 2:
		var q := Vector2(float(v[2 * i]), float(v[2 * i + 1])) * 0.1 * sc * K
		loop.append(pos + q.rotated(th))
	var ring := {"kind": "star", "t": 1.9}
	loop = TownRing.offset_loop(loop, -TownRing.thickness(ring) * K * 0.5)
	var g: int = int(trace["gate"])
	var gate_mid := (loop[g] + loop[(g + 1) % loop.size()]) * 0.5
	ring["runs"] = TownRing.clip_runs(loop, true, [[gate_mid, 1.9 * K]])
	ring["parade"] = TownRing.offset_loop(loop, -TownRing.thickness(ring) * K * 0.5)   # the ground inside the ramparts
	ring["seed"] = int(pos.x) + int(pos.y)
	wrings.append(ring)
	items.append([pos, "camp_flag", 0])


## True when a disc of radius rad round p is all sea, with a margin (px of depth) off the coast.
static func _wet(p: Vector2, rad: float, margin: float) -> bool:
	if depth(p) > -margin:
		return false
	for k in 8:
		var a := TAU * float(k) / 8.0
		if depth(p + Vector2(cos(a), sin(a)) * rad) > -margin:
			return false
	return true


## The spot in the water off a shore point (nv points to the sea) where fleets in port wait: the nearest open
## water along the harbour side, Vector2.ZERO when there is none.
static func _find_water(sp: Vector2, nv: Vector2) -> Vector2:
	var tg := Vector2(-nv.y, nv.x)
	for d in [17.0, 22.0, 28.0, 36.0, 46.0, 58.0, 72.0]:
		for t in [0.0, -8.0, 8.0, -16.0, 16.0]:
			var q: Vector2 = sp + nv * float(d) * K + tg * float(t) * K
			if _wet(q, 7.0 * K, 2.0):
				return q
	return Vector2.ZERO


## True when a hull of this length lying at yaw hd centred on q is wholly on water (every footprint point).
static func _hull_wet(q: Vector2, hd: int, length: float, margin: float) -> bool:
	var ax := _dir8(hd)
	var pe := Vector2(-ax.y, ax.x)
	var half := length * 0.5 * K
	var beam := length * 0.2 * K
	for e in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		for b in [-1.0, 0.0, 1.0]:
			if depth(q + ax * half * float(e) * 1.1 + pe * beam * float(b)) > -margin:
				return false
	return true


## Moored ships lying along the quay, at most two, on open water only (the whole hull tested against the coast
## field with a margin, searching seawards), kept apart from each other and from the fleet spot `water` (so a
## fleet marker never sits on a hull). Ships heading due north / south read as slivers (bow-on), so they lie on
## the nearest diagonal instead. [[pos, "ship_<kind>", heading], ...]
static func _moored(s: Dictionary, f: Dictionary, lvl: int, water: Vector2) -> Array:
	var shore: Array = s["shore"]
	var n := shore.size()
	if n < 3 or water == Vector2.ZERO:
		return []
	var mid := n / 2
	var want := (1 if lvl >= 1 else 0) + int(f["market"]) + (1 if lvl >= 2 else 0)
	if str(f["style"]) == "haven":
		want = 1 + lvl
	want = mini(want, 2)
	var sp: Vector2 = (shore[mid] as Array)[0]
	var nv: Vector2 = (shore[mid] as Array)[1]
	var tg := Vector2(-nv.y, nv.x)
	var kinds := ["brigantine", "frigate"]
	if str(f["style"]) == "haven":
		kinds = ["sloop", "brigantine"]
	elif CData.pack != "west":
		kinds = ["trireme", "lembos"]   # (R3) Rome's quays: galleys, not the West's sail ships
	var lens := {"sloop": 17.0, "brigantine": 22.0, "frigate": 30.0, "galleon": 36.0, "lembos": 18.0, "trireme": 28.0}
	# which way the fleet row of a port runs (away from the town): ships go the other way along the quay
	var c: Vector2 = s["c"]
	var row := -1.0 if water.x < c.x else 1.0
	var sgn := -1.0 if tg.x * row > 0.0 else 1.0
	# a hull lies along the quay: the closest yaw to the tangent among those that read as ships (not 2 / 6)
	var hd := 0
	var best := -2.0
	for k in [0, 1, 3, 4, 5, 7]:
		var dd := absf(_dir8(k).dot(tg))
		if dd > best:
			best = dd
			hd = k
	var out: Array = []
	for i in want:
		var kd: String = kinds[i]
		var ln := float(lens[kd])
		var found := false
		for t in [30.0, 58.0, -30.0, -58.0]:
			for d in [20.0, 28.0, 38.0, 50.0]:
				var q: Vector2 = sp + tg * sgn * float(t) * K + nv * float(d) * K
				if not _hull_wet(q, hd, ln, 3.0):
					continue
				if q.distance_to(water) < (ln * 0.5 + 32.0) * K:
					continue
				var clash := false
				for o in out:
					var oo: Array = o
					var ol := float(lens[str(oo[1]).substr(5)])
					if q.distance_to(oo[0] as Vector2) < (ln * 0.5 + ol * 0.5 + 16.0) * K:
						clash = true
				if clash:
					continue
				out.append([q, "ship_" + kd, hd])
				found = true
				break
			if found:
				break
	return out


## A besieger's camp just outside the town, on land only: a palisade of stakes and earthworks with guns facing
## the walls, canvas tents in rows behind it (denser where the coast cuts the ring), campfires, the besieger's flags.
static func _siege_camp(s: Dictionary, f: Dictionary, items: Array) -> void:
	var c: Vector2 = s["c"]
	var rad: PackedFloat32Array = s["rad"]
	var fac: int = f["siege"]
	var a0 := float(posmod(int(c.x) * 7 + int(c.y) * 3, 360)) * PI / 180.0
	var rm := _max_rad(rad)
	var n := 30
	var ok: Array = []
	var nvalid := 0
	for k in n:
		var a := a0 + TAU * float(k) / float(n)
		var u := Vector2(cos(a), sin(a))
		var rr := maxf(rad_at(rad, a), rm * 0.72) * 1.12 + 4.0 * K
		var q := c + u * rr
		var good := depth(q) >= 2.5 and _slope(q) <= 35.0 and depth(c + u * (rr + 8.0 * K)) >= 2.5
		ok.append(good)
		if good:
			nvalid += 1
	var dense := nvalid < int(n * 0.8)
	for k in n:
		if not bool(ok[k]):
			continue
		var a := a0 + TAU * float(k) / float(n)
		var u := Vector2(cos(a), sin(a))
		var rr := maxf(rad_at(rad, a), rm * 0.72) * 1.12 + 4.0 * K
		var q := c + u * rr
		var tang := Vector2(-u.y, u.x)
		var yw := yaw_along(tang)
		# the line facing the walls: guns on earthworks, stakes between, a flag now and then
		if k % 6 == 0:
			if _free(items, q, 2.5 * K):
				items.append([q + u * 1.5 * K, "camp_earth", yw, fac])
				items.append([q - u * 0.5 * K, "cannon", yaw_facing(-u), fac])
		elif k % 10 == 3:
			if _free(items, q, 1.0 * K):
				items.append([q + u * 2.0 * K, "camp_flag", 0, fac])
		elif _free(items, q, 2.5 * K):
			items.append([q, "camp_stakes", yw, fac])
		# tents in rows behind, a campfire between
		for row in (3 if dense else 2):
			var off := (8.0 + 6.5 * float(row)) * K
			var kk := float(k) + (0.5 if row % 2 == 1 else 0.0)
			var a2 := a0 + TAU * kk / float(n)
			var u2 := Vector2(cos(a2), sin(a2))
			var q2 := c + u2 * (maxf(rad_at(rad, a2), rm * 0.72) * 1.12 + 4.0 * K + off)
			if depth(q2) < 2.5 or _slope(q2) > 35.0 or not _free(items, q2, 3.0 * K):
				continue
			items.append([q2, "camp_tent", yaw_along(Vector2(-u2.y, u2.x)), fac])
		if k % 3 == 1:
			var q3 := c + u * (rr + 14.0 * K) + tang * 4.5 * K
			if depth(q3) >= 2.5 and _free(items, q3, 2.0 * K):
				items.append([q3, "camp_fire", 0, fac])

static func _house_name(style: String, h: int, lvl: int, s: Dictionary) -> String:
	match style:
		"town":
			var col: String = WALL_COLS[h % WALL_COLS.size()]
			var tall := (lvl >= 1 and h % 4 == 3) or (lvl == 2 and h % 3 == 0)
			var dry := false
			if h % 5 == 0 and lvl >= 1 and not bool(s["hill"]):
				dry = true
			if dry:
				return "adobe_sa" if h % 2 == 0 else "adobe_wh"
			return ("house_m_" if tall else "house_s_") + col
		"roman":
			return "roman_house" if lvl >= 1 else "hovel"
		"native":
			return "palapa" if h % 5 == 0 else "hut"
		"maya":
			return "maya_house" if h % 3 != 0 else "palapa"
		"haven":
			return ["shack_a", "shack_b", "tent", "shack_a", "shack_b", "barrels", "cannon"][h % 7]
	return "hut"


## The wall ring round the town: the footprint's loop (smoothed, one sample every 6 m) as a mitred ring (town_ring.gd)
## with towers and a gate (sprites, where the main street leaves the town; the ring stops at them) and the harbour
## side left open. Level 1 / 2 / 3 keep their kind (palisade, stone, bastioned).
static func _walls(s: Dictionary, sc: float, walls: int, style: String, harbour: bool, items: Array, out: Array, rkey: String = "", wrings: Array = []) -> void:
	var c: Vector2 = s["c"]
	var rad: PackedFloat32Array = s["rad"]
	var kind := "pal"
	if style == "town" or style == "roman":
		kind = "pal" if walls == 1 else ("stone" if walls == 2 else "bast")
	if rkey == "campeche":
		kind = "bast"      # the 1686 walls with their baluartes
	var west_port := CData.pack == "west" and style == "town" and harbour and rkey != "campeche"
	if west_port and walls == 1:
		return             # a harbour fort beside an open town (the West walls history), no circuit yet
	var sea_thr := 0.3 if (west_port and walls == 2) else 0.78   # level 2: a landward wall only, level 3: the full curtain
	var cd: Vector2 = s["cdir"]
	var wsc := 0.93
	# the gate: where the main street's far end leaves the town, on the land side
	var ga := 0.0
	var best := -1e9
	var main: PackedVector2Array = (s["streets"] as Array)[0]
	for end in [main[0], main[main.size() - 1]]:
		var dv: Vector2 = (end as Vector2) - c
		var sco := dv.length()
		if harbour and dv.length() > 0.1:
			sco -= 200.0 * maxf(0.0, dv.normalized().dot(cd))
		if sco > best:
			best = sco
			ga = atan2(dv.y, dv.x)
	# the loop: N samples from the gate round, the radius smoothed over its neighbours
	var rm := 0.0
	for k in 24:
		var a0 := TAU * float(k) / 24.0
		var u0 := Vector2(cos(a0), sin(a0))
		rm += rad_at(rad, a0) * sc * _lvl_dir(s, u0, sc) * wsc / 24.0
	var N := clampi(int(round(TAU * rm / (6.0 * K))), 18, 72)
	var da := TAU / float(N)
	var rr := PackedFloat32Array()
	for j in N:
		var aj := ga + da * float(j)
		var vals := 0.0
		for dd in [-1.0, 0.0, 1.0]:
			var ak: float = aj + da * float(dd)
			var uk := Vector2(cos(ak), sin(ak))
			vals += rad_at(rad, ak) * sc * _lvl_dir(s, uk, sc) * wsc * (0.5 if dd == 0.0 else 0.25)
		rr.append(vals)
	var loop := PackedVector2Array()
	for j in N:
		var aj2 := ga + da * float(j)
		loop.append(c + Vector2(cos(aj2), sin(aj2)) * rr[j])
	# the opening where the harbour is and where the wall would stand in the sea
	var open := PackedByteArray()
	for j in N:
		var mid := (loop[j] + loop[(j + 1) % N]) * 0.5
		var skip := false
		if harbour:
			var md := (mid - c)
			if md.length() > 0.1 and md.normalized().dot(cd) > sea_thr:
				skip = true
		if depth(mid) < 1.5:
			skip = true
		open.append(1 if skip else 0)
	if CData.pack == "rome" and style == "roman" and walls >= 2:
		_ancient(s, walls, loop, open, ga, items, out, wrings)
		return
	# the gate and the towers: sprites on the loop; the ring ends at their body
	var wkit: Dictionary = (WALL_KIT["rome" if CData.pack == "rome" else "west"] as Dictionary).get(kind, (WALL_KIT["west"] as Dictionary)[kind])
	var gname: String = wkit["gate"]
	var gate_rc := (4.0 if kind == "pal" else 4.3) * K
	var tower_every := 5 if kind != "pal" else (3 if (style == "native" and walls >= 2) else 4)
	var tower_rc: float = float({"pal": 0.95, "stone": 2.6, "bast": 3.8}[kind]) * K
	var circles: Array = [[loop[0], gate_rc]]
	var tangent := loop[1 % N] - loop[N - 1]
	var mine: Array = [[loop[0], gname, yaw_along(tangent)]]
	if kind == "bast" and rkey == "campeche":
		tower_rc = 3.4 * K
	for j in range(2, N - 1):
		if j % tower_every != 2 or open[j - 1] != 0:
			continue
		var vtx := loop[j]
		var tname: String = wkit["tower"]
		if kind == "bast":
			mine.append([vtx, "baluarte" if rkey == "campeche" else tname, yaw_facing(vtx - c)])
		else:
			mine.append([vtx, tname, 0])
		circles.append([vtx, tower_rc])
	var runs := TownRing.clip_runs(loop, true, circles, open)
	if not runs.is_empty():
		wrings.append({"kind": kind, "runs": runs, "seed": int(c.x) * 7 + int(c.y)})
	# the towers and the gate and the town share one y order
	for o in mine:
		out.append(o)
		items.append(o)


## Radius (px) of the disc a kit piece cuts out of a ring (its footprint's larger half side, tightened).
static func _kit_rc(name: String) -> float:
	var pd := pd_of(name)
	return maxf(float(pd[1]), float(pd[2])) * 0.87 * K


## The point at arc length dist (px) from vertex j along the closed loop, going `dir` (+1 / -1); [point, edge index].
static func _arc_from(loop: PackedVector2Array, j: int, dist: float, dir: int) -> Array:
	var n := loop.size()
	var cur := loop[j]
	var k := j
	var left := dist
	for _i in n:
		var nk := posmod(k + dir, n)
		var seg := cur.distance_to(loop[nk])
		if seg >= left:
			return [cur.lerp(loop[nk], left / maxf(seg, 0.001)), k if dir > 0 else nk]
		left -= seg
		cur = loop[nk]
		k = nk
	return [cur, k]


## Rome's ancient wall (levels 2 and 3, view only): a stone curtain on the trace `_walls` walked, with square towers
## at the trace's corners and every `every` metres, a gate flanked by two towers on the landward road (level 3: on every
## road that leaves the town) and, at level 3, a citadel: an inner walled enclosure with corner towers on the highest
## ground. No bastions, no star. The trace, its openings at the harbour and in the sea are `_walls`'.
static func _ancient(s: Dictionary, walls: int, loop: PackedVector2Array, open: PackedByteArray, ga: float, items: Array, out: Array, wrings: Array) -> void:
	var c: Vector2 = s["c"]
	var N := loop.size()
	var kind := "stone" if walls == 2 else "stone_hi"
	var kit: Dictionary = (WALL_KIT["rome"] as Dictionary)[kind]
	var gname: String = kit["gate"]
	var tname: String = kit["tower"]
	var gtname: String = kit["gate_tower"]
	var trad := _kit_rc(tname)
	var gtr := _kit_rc(gtname)
	var gate_rc := 4.3 * K
	var every := float(kit["every"]) * K
	var da := TAU / float(N)
	var mine: Array = []
	var circles: Array = []
	# the gates: the main street's end (vertex 0) and at level 3 every road that leaves the town
	var gates: Array = [0]
	if walls >= 3:
		for line in s["streets"]:
			var pl: PackedVector2Array = line
			for end in [pl[0], pl[pl.size() - 1]]:
				var dv: Vector2 = (end as Vector2) - c
				var j := posmod(int(round((atan2(dv.y, dv.x) - ga) / da)), N)
				if dv.length() < (loop[j] - c).length() * 0.7 or gates.size() >= 4:
					continue
				if open[j] != 0 or open[posmod(j - 1, N)] != 0 or depth(loop[j]) < 1.5:
					continue
				var apart := true
				for g in gates:
					if loop[j].distance_to(loop[int(g)]) < 26.0 * K:
						apart = false
				if apart:
					gates.append(j)
	var towers: Array = []   # [point, name, radius]
	for g in gates:
		var gp := loop[int(g)]
		var tangent := loop[(int(g) + 1) % N] - loop[posmod(int(g) - 1, N)]
		mine.append([gp, gname, yaw_along(tangent)])
		circles.append([gp, gate_rc])
		for dir in [1, -1]:
			var fl := _arc_from(loop, int(g), gate_rc + gtr * 0.85, dir)
			var fp: Vector2 = fl[0]
			if open[int(fl[1])] != 0 or depth(fp) < 1.5:
				continue
			towers.append([fp, gtname, gtr])
	# the curtain's towers: at corners first, then every `every` metres from the last
	var acc := 0.0
	for j in range(1, N):
		acc += loop[j].distance_to(loop[j - 1])
		if gates.has(j):
			acc = 0.0
			continue
		if open[j] != 0 or open[j - 1] != 0 or depth(loop[j]) < 1.5:
			continue
		var d0 := loop[j] - loop[j - 1]
		var d1 := loop[(j + 1) % N] - loop[j]
		var turn := absf(d0.angle_to(d1))
		if acc < every * (0.55 if turn > 0.2 else 1.0):
			continue
		var near := false
		for g in gates:
			if loop[j].distance_to(loop[int(g)]) < gate_rc + gtr * 2.0 + trad:
				near = true
		for t in towers:
			if loop[j].distance_to(t[0] as Vector2) < every * 0.5:
				near = true
		if near:
			continue
		towers.append([loop[j], tname, trad])
		acc = 0.0
	for t in towers:
		mine.append([t[0], t[1], 0])
		circles.append([t[0], float(t[2])])
	var runs := TownRing.clip_runs(loop, true, circles, open)
	if not runs.is_empty():
		wrings.append({"kind": kind, "runs": runs, "seed": int(c.x) * 7 + int(c.y)})
	if walls >= 3:
		_arx(s, kit, loop, mine, wrings, items)
	for o in mine:
		out.append(o)
		items.append(o)


## The citadel of an ancient town of wall level 3: a square walled enclosure with a tower at each corner and a gate
## on the side towards the town, the keep inside, on the highest ground of the footprint (`s["fort"]`; the enclosure
## slides towards the centre when it does not fit inside the wall).
static func _arx(s: Dictionary, kit: Dictionary, loop: PackedVector2Array, mine: Array, wrings: Array, items: Array) -> void:
	var fp: Vector2 = s["fort"]
	if fp == Vector2.ZERO:
		return
	var c: Vector2 = s["c"]
	var atn: String = kit["arx_tower"]
	var agn: String = kit["arx_gate"]
	var kn: String = kit["keep"]
	var atr := _kit_rc(atn)
	var place := Vector2.ZERO
	var half := 0.0
	for k in [0.0, 0.1, 0.2, 0.3]:
		for hm in [8.0, 7.0, 6.2]:
			var p := fp.lerp(c, k)
			var good := p.distance_to(c) > 12.0 * K
			var h: float = hm * K
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var q := p + Vector2(sx * h, sy * h)
					if not (_in_loop(loop, q, 0.5 * K) and depth(q) >= 3.0):
						good = false
			if good and place == Vector2.ZERO:
				place = p
				half = h
	if place == Vector2.ZERO:
		return
	# houses the enclosure stands on make room (the plan kept the citadel's own ground clear)
	var keep_items: Array = []
	for it in items:
		var o2: Array = it
		var q2: Vector2 = (o2[0] as Vector2) - place
		if _burnable(str(o2[1])) and absf(q2.x) < half + 2.0 * K and absf(q2.y) < half + 2.0 * K:
			continue
		keep_items.append(it)
	if keep_items.size() != items.size():
		items.clear()
		items.append_array(keep_items)
	# the keep is the tower the plan stood on the citadel's ground (the battle plan's agreement: no piece is added), moved with the enclosure
	for it in items:
		var o: Array = it
		if str(o[1]) == kn and (o[0] as Vector2).distance_to(fp) < 0.5:
			o[0] = place
	var sq := PackedVector2Array([place + Vector2(-half, -half), place + Vector2(half, -half), place + Vector2(half, half), place + Vector2(-half, half)])
	# the gate on the side facing the town's centre
	var best := -2.0
	var gside := 0
	for e in 4:
		var dn := TownRing.out_normal(sq[e], sq[(e + 1) % 4]).dot((c - place).normalized())
		if dn > best:
			best = dn
			gside = e
	var gmid := (sq[gside] + sq[(gside + 1) % 4]) * 0.5
	var circles: Array = [[gmid, 4.0 * K]]
	mine.append([gmid, agn, yaw_along(sq[(gside + 1) % 4] - sq[gside])])
	for q in sq:
		circles.append([q, atr])
		mine.append([q, atn, 0])
	var runs := TownRing.clip_runs(sq, true, circles)
	if not runs.is_empty():
		wrings.append({"kind": "stone", "runs": runs, "seed": int(place.x) * 5 + int(place.y)})


## True when q lies inside the closed loop with at least `margin` px to its edges.
static func _in_loop(loop: PackedVector2Array, q: Vector2, margin: float) -> bool:
	if not Geometry2D.is_point_in_polygon(q, loop):
		return false
	var n := loop.size()
	for j in n:
		var cp := Geometry2D.get_closest_point_to_segment(q, loop[j], loop[(j + 1) % n])
		if q.distance_to(cp) < margin:
			return false
	return true


## Atlas sprite name of a piece at a yaw, falling back to the nearest yaw that was rendered.
static func sprite(table: Dictionary, name: String, yaw: int) -> String:
	if name.begins_with("ship_"):
		var sk := "%s__h%d" % [name, posmod(yaw, 8)]
		return sk if table.has(sk) else ""
	for off in [0, 1, -1, 2, -2, 3, -3, 4]:
		var k := posmod(yaw + off, 8)
		var key := "p_%s__y%d" % [name, k]
		if table.has(key):
			return key
	return ""
