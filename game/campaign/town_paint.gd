extends Node
## The ground of the overworld towns (view only): painted per town into a tile of ONE atlas texture (a SubViewport),
## drawn over the land and under the pieces by one mesh of one quad a town (town_ground.gdshader), lit and graded by
## the land's own function (table_land.gdshaderinc), so a town reads as a model set into the board.
##
## A tile covers the town's footprint, its clearing and all its field sites (site rect + a margin). Texel scale: at most
## 0.5 map px on Graphics High (atlas up to 4096 wide, 2048 high), 1.0 on Low (2048 x 1024); when the towns do not
## fit, the largest tiles take a coarser scale first, never the smallest. A tile is repainted only when its town's plan
## changes (the viewport keeps the others: every tile erases itself before it paints, so a pass is idempotent), and the
## first bake is spread over frames (a few tiles a frame, `BUDGET_MS`): a tile is invisible until painted.
## One tile: lawn clearing, packed earth in the region's soil with a noise-broken edge (scuffs, worn grass, tufts),
## streets and plaza, tracks as wheel ruts, fields as crop rows with a hedge, orchards as rows of crowns, the quay, the
## pieces' contact lines and cast shadows from a height table, the parade grounds and the ring walls' foot; then a
## shore band of sand (town_shore.gdshader) and the coast mask (town_coast_mask.gdshader) that clears the tile
## over water. The landscape's own trees' and rocks' shadows (whole map) are painted into a second, coarse texture
## (`shade_texture`) the land shader reads; the ring trees' shadows of a town are in its tile.
## The whole-map `towns` texture of before is gone: this is what replaces it.

const CData := preload("res://campaign/cdata.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
const GroundPalette := preload("res://game/ground_palette.gd")
const Quality := preload("res://game/quality.gd")
const TownRing := preload("res://game/campaign/town_ring.gd")
const MASK_SHADER := preload("res://game/campaign/town_coast_mask.gdshader")
const SHORE_SHADER := preload("res://game/campaign/town_shore.gdshader")

const STONE := Color(0.80, 0.75, 0.62)
const PLAZA := Color(0.88, 0.83, 0.70)
const SHADOW := Color(0.14, 0.09, 0.04)

## Crops by index, West then Rome: [tint (the hue the crop pulls the ground's colour towards), furrow tint, mean luminance as a
## fraction of the ground's, spacing in metres, row width / spacing]. A field takes its two row tones from the region's ground colour
## (`crop_tones`): lighter and yellower for cane and grain, fresher for young crop, ochre for fallow, darker only for tobacco (never
## under 0.75 of the ground's luminance) and the orchards.
const CROPS_WEST := [
	[Color(0.36, 0.55, 0.36), Color(0.30, 0.42, 0.28), 1.08, 1.4, 0.55],     # sugar cane: blue-green, pale tops
	[Color(0.44, 0.60, 0.26), Color(0.40, 0.46, 0.22), 1.04, 1.3, 0.55],     # maize: young, fresh green
	[Color(0.32, 0.46, 0.24), Color(0.44, 0.36, 0.22), 0.85, 2.0, 0.62],     # tobacco: the darkest crop, wide rows
	[Color(0.44, 0.60, 0.30), Color(0.44, 0.60, 0.30), 1.05, 2.0, 0.0],      # pasture
]
const CROPS_ROME := [
	[Color(0.78, 0.66, 0.30), Color(0.60, 0.48, 0.24), 1.10, 1.2, 0.60],     # wheat: gold
	[Color(0.40, 0.44, 0.24), Color(0.62, 0.54, 0.38), 0.92, 2.0, 0.34],     # vines: rows on pale earth
	[Color(0.64, 0.50, 0.30), Color(0.52, 0.40, 0.24), 1.04, 1.6, 0.50],     # fallow: ochre furrows
	[Color(0.44, 0.60, 0.30), Color(0.44, 0.60, 0.30), 1.05, 2.0, 0.0],      # pasture
]

## The pieces' heights as the view draws them (metres: the model's height times its exaggeration), by name or prefix.
## Where a piece is not listed the shadow is sized from the rule data's height as it always was.
const HEIGHT_M := {"house_s": 6.5, "house_m": 9.5, "adobe": 4.0, "mansion": 9.5, "chapel": 12.5, "church": 17.0, "cathedral": 20.0}
const SHADOW_LEN := 0.5       # a listed height's shadow: this many metres of shadow a metre of height
const SHADOW_LEN_OLD := 0.34  # the rule data's heights (CTown.PD) as before
const FOOT_MARGIN := 10.0     # world px of tile round the content (the feather)
const GUTTER := 2             # atlas px between tiles
const BUDGET_MS := 22.0       # CPU ms of tile painting a frame while baking
const TARGET_BEST := 0.5      # map px a texel, High
const TARGET_LOW := 1.0

var world := Vector2(3760.0, 2350.0)
var low := false
var best_px := 0.5            # map px a texel at best (0.5 High, 1.0 Low)
var max_w := 4096
var max_h := 2048
var atlas_size := Vector2i(8, 8)
var shade_px := 2.0           # map px a texel of the shade texture
var mesh: ArrayMesh = null
var bake_count := 0
var last_ms := 0.0            # CPU ms of the last tile painted
var total_ms := 0.0           # CPU ms of all tile painting since the last layout
var worst_batch_ms := 0.0     # the most CPU ms one tile took
var sect_ms := {}             # CPU ms of tile painting by section (ground, halos, fields, tracks, streets, contact, shadows)
var paints := {}              # region -> times its tile was painted
var coarse := 0               # tiles that took a scale coarser than best

var _vp: SubViewport = null
var _shade_vp: SubViewport = null
var _shade_drawer: Node2D = null
var _tiles := {}              # region -> {rect, px, sx, sy, ctl, drawer, shore, hash, entry}
var _sig := []
var _queue: Array = []
var _shown: Array = []
var _roads: Array = []
var _trees: Array = []
var _specks: Array = []
var _ring: Dictionary = {}
var _shade_dirty := false
var _pack := "west"
var _noise := FastNoiseLite.new()
var _coast_tex: Texture2D = null
var _field_px := Vector2(2760.0, 1400.0)
var _avg_ms := 6.0
var _mask_mat: ShaderMaterial = null


func setup(world_size: Vector2) -> void:
	world = world_size
	low = Quality.is_low()
	best_px = TARGET_LOW if low else TARGET_BEST
	max_w = 2048 if low else 4096
	max_h = 1024 if low else 2048
	shade_px = 3.0 if low else 2.0
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.16
	_noise.seed = 5
	_vp = SubViewport.new()
	_vp.size = atlas_size
	_vp.transparent_bg = true
	_vp.disable_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	add_child(_vp)
	_shade_vp = SubViewport.new()
	_shade_vp.size = Vector2i(int(ceil(world.x / shade_px)), int(ceil(world.y / shade_px)))
	_shade_vp.transparent_bg = true
	_shade_vp.disable_3d = true
	_shade_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_shade_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	add_child(_shade_vp)
	_shade_drawer = Node2D.new()
	_shade_drawer.scale = Vector2.ONE / shade_px
	_shade_drawer.draw.connect(_paint_shade)
	_shade_vp.add_child(_shade_drawer)


## The atlas of the tiles (a viewport texture: no mipmaps; the shader averages taps for far zooms).
func atlas_texture() -> Texture2D:
	return _vp.get_texture() if _vp != null else null


## A crop row's period in texels at the best scale (about 1.7 map px, 1.5 times that on Low): the ground shader fades the rows
## to the field's flat tone when a row is under about 1.5 screen px.
func row_texels() -> float:
	return 1.7 * (1.5 if low else 1.0) / best_px


## The landscape's cast shadows over the whole map (coarse; premultiplied).
func shade_texture() -> Texture2D:
	return _shade_vp.get_texture() if _shade_vp != null else null


## The coast field (128 + signed km) and the world px it covers: the tiles clip themselves to the land by it.
## Call before bake.
func set_coast(tex: Texture2D, field_px: Vector2) -> void:
	_coast_tex = tex
	_field_px = field_px
	_mask_mat = null


## The landscape's models (trees, rocks; landtrees.gd): their cast shadows go into the shade texture; a town's ring
## trees' shadows into its tile.
func set_landscape(trees: Array, specks: Array, ring: Dictionary) -> void:
	if trees.size() != _trees.size() or specks.size() != _specks.size() or (trees.size() > 0 and not is_same(trees, _trees)) or (specks.size() > 0 and not is_same(specks, _specks)):
		_shade_dirty = true
	_trees = trees
	_specks = specks
	_ring = ring


## True while tiles wait to be painted.
func busy() -> bool:
	return not _queue.is_empty()


func stats() -> Dictionary:
	var bytes := atlas_size.x * atlas_size.y * 4
	var sb := _shade_vp.size.x * _shade_vp.size.y * 4 if _shade_vp != null else 0
	return {"tiles": _tiles.size(), "atlas": str(atlas_size), "best_px": best_px, "coarse": coarse, "atlas_MB": snappedf(float(bytes) / 1048576.0, 0.01),
		"shade": str(_shade_vp.size if _shade_vp != null else Vector2i.ZERO), "shade_px": shade_px, "shade_MB": snappedf(float(sb) / 1048576.0, 0.01),
		"total_ms": snappedf(total_ms, 0.1), "sect_ms": sect_ms, "worst_tile_ms": snappedf(worst_batch_ms, 0.1), "last_ms": last_ms}


## A town's tile: {rect (world px), px (atlas rect), sx, sy} or {} when it has none.
func tile_of(r: int) -> Dictionary:
	return _tiles.get(r, {})


# ------------------------------------------------------------------ layout

## The world rect a site's tile covers: footprint with its clearing and every field site, plus the feather.
static func site_rect(s: Dictionary) -> Rect2:
	var c: Vector2 = s["c"]
	var rm := TownPlan._max_rad(s["rad"])
	var rc := Rect2(c - Vector2.ONE * rm * 1.45, Vector2.ONE * rm * 2.9)
	for fd in s["fields"]:
		for q in (fd as Dictionary)["quad"]:
			rc = rc.expand(q)
	rc = rc.grow(FOOT_MARGIN)
	return Rect2(rc.position.floor(), rc.size.ceil())


## Paint these towns ([[plan, site, region], ...]) with the roads (world px polylines) the tracks join. Lays the atlas out
## again when a site's rect changed or a town came or went; otherwise queues only the towns whose plan changed.
func bake(entries: Array, roads: Array) -> void:
	if _vp == null:
		return
	_roads = roads
	_pack = CData.pack
	var sig: Array = []
	var rects := {}
	for e in entries:
		var rc := site_rect(e[1])
		rects[int(e[2])] = rc
		sig.append([int(e[2]), rc, low, _pack])
	if sig != _sig:
		_sig = sig
		_layout(rects)
	for e in entries:
		var r := int(e[2])
		var t: Dictionary = _tiles[r]
		var ring: Array = _ring.get(r, [])
		var soil := _soil(r)
		var lawn := _lawn(r)
		var h := hash([e[0], ring, _pack, soil, lawn, roads.size()])
		if int(t.get("hash", 0)) != h or not t.has("entry"):
			t["hash"] = h
			t["entry"] = [e[0], e[1], r, lawn, soil, ring, _pack]
			_shore_params(t, e[1])
			if not _queue.has(r):
				_queue.append(r)
	if _shade_dirty:
		_shade_dirty = false
		_shade_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_shade_drawer.queue_redraw()
	bake_count += 1


func _shore_params(t: Dictionary, s: Dictionary) -> void:
	var n: Node2D = t["shore"]
	if _coast_tex == null:
		n.visible = false
		(t["mask"] as Node2D).visible = false
		return
	var rm := TownPlan._max_rad(s["rad"])
	var sm := ShaderMaterial.new()
	sm.shader = SHORE_SHADER
	sm.set_shader_parameter("coast", _coast_tex)
	sm.set_shader_parameter("field_px", _field_px)
	sm.set_shader_parameter("town_c", s["c"])
	sm.set_shader_parameter("town_r", Vector2(rm + 4.0, rm * 1.55 + 10.0))
	sm.set_shader_parameter("sand", Vector3(0.90, 0.82, 0.60))
	n.material = sm
	if _mask_mat == null:
		_mask_mat = ShaderMaterial.new()
		_mask_mat.shader = MASK_SHADER
		_mask_mat.set_shader_parameter("coast", _coast_tex)
		_mask_mat.set_shader_parameter("field_px", _field_px)
	(t["mask"] as Node2D).material = _mask_mat
	n.visible = true
	(t["mask"] as Node2D).visible = true


func _layout(rects: Dictionary) -> void:
	for t in _tiles.values():
		(t["ctl"] as Control).queue_free()
	_tiles = {}
	_queue = []
	_shown = []
	var regs: Array = rects.keys()
	regs.sort()
	var ks := {}
	for r in regs:
		ks[r] = best_px
	var place := {}
	var used_h := 0
	for _it in 400:
		var items: Array = []
		for r in regs:
			var rc: Rect2 = rects[r]
			var k: float = 1.0 / float(ks[r])
			items.append([r, int(ceil(rc.size.x * k / 2.0)) * 2, int(ceil(rc.size.y * k / 2.0)) * 2])
		items.sort_custom(func(a, b): return int(a[2]) > int(b[2]) or (int(a[2]) == int(b[2]) and int(a[1]) > int(b[1])))
		var x := 0
		var y := 0
		var rowh := 0
		place = {}
		for it in items:
			var w: int = it[1]
			var hgt: int = it[2]
			if x + w > max_w:
				x = 0
				y += rowh + GUTTER
				rowh = 0
			place[it[0]] = Rect2i(x, y, w, hgt)
			x += w + GUTTER
			rowh = maxi(rowh, hgt)
		used_h = y + rowh
		if used_h <= max_h:
			break
		# does not fit: the largest tile takes a coarser scale (never the smallest)
		var big := -1
		var ba := -1.0
		for r in regs:
			var a: float = float((place[r] as Rect2i).get_area())
			if a > ba:
				ba = a
				big = r
		ks[big] = float(ks[big]) * 1.07
	atlas_size = Vector2i(max_w, maxi(8, int(ceil(float(used_h) / 8.0)) * 8))
	_vp.size = atlas_size
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	coarse = 0
	total_ms = 0.0
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for r in regs:
		var rc: Rect2 = rects[r]
		var px: Rect2i = place[r]
		if float(ks[r]) > best_px + 0.001:
			coarse += 1
		var t := {"rect": rc, "px": px, "sx": float(px.size.x) / rc.size.x, "sy": float(px.size.y) / rc.size.y, "scale": ks[r]}
		var ctl := Control.new()
		ctl.position = Vector2(px.position)
		ctl.size = Vector2(px.size)
		ctl.clip_contents = true
		ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ctl.visible = false
		_vp.add_child(ctl)
		var er := Node2D.new()
		var em := ShaderMaterial.new()
		em.shader = _eraser_shader()
		er.material = em
		var sz := Vector2(px.size)
		er.draw.connect(func(): er.draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0)))
		ctl.add_child(er)
		var dr := Node2D.new()
		dr.scale = Vector2(t["sx"], t["sy"])
		dr.position = -rc.position * dr.scale
		dr.draw.connect(_paint_tile.bind(dr, r))
		ctl.add_child(dr)
		for nm in ["shore", "mask"]:
			var n := Node2D.new()
			n.draw.connect(func(): n.draw_rect(rc, Color.WHITE))
			dr.add_child(n)
			t[nm] = n
		t["ctl"] = ctl
		t["drawer"] = dr
		_tiles[r] = t
		var b := verts.size()
		verts.append_array(PackedVector2Array([rc.position, Vector2(rc.end.x, rc.position.y), rc.end, Vector2(rc.position.x, rc.end.y)]))
		var u0 := Vector2(px.position) / Vector2(atlas_size)
		var u1 := Vector2(px.end) / Vector2(atlas_size)
		uvs.append_array(PackedVector2Array([u0, Vector2(u1.x, u0.y), u1, Vector2(u0.x, u1.y)]))
		idx.append_array(PackedInt32Array([b, b + 1, b + 2, b, b + 2, b + 3]))
	mesh = ArrayMesh.new()
	if not regs.is_empty():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_INDEX] = idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


## Writes transparent over what is there (blend disabled): a tile clears itself before it paints.
static var _erase: Shader = null


static func _eraser_shader() -> Shader:
	if _erase == null:
		_erase = Shader.new()
		_erase.code = "shader_type canvas_item;\nrender_mode blend_disabled;\nvoid fragment() { COLOR = vec4(0.0); }\n"
	return _erase


func _process(_delta: float) -> void:
	for r in _shown:
		if _tiles.has(r):
			(_tiles[r]["ctl"] as Control).visible = false
	_shown = []
	if _queue.is_empty():
		return
	var used := 0.0
	while not _queue.is_empty() and (used == 0.0 or used + _avg_ms <= BUDGET_MS):
		var r: int = _queue.pop_front()
		if not _tiles.has(r):
			continue
		var t: Dictionary = _tiles[r]
		(t["ctl"] as Control).visible = true
		(t["drawer"] as Node2D).queue_redraw()
		_shown.append(r)
		used += _avg_ms
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


# ------------------------------------------------------------------ colours

## The region's packed earth: pale dust on arid ground, red-brown in the jungle, brown on temperate land, the stone of rocky
## ground (the battle maps colour their soil from the same palettes).
func _soil(r: int) -> Color:
	var reg: Dictionary = CData.REGIONS[r]
	var pi := int(reg["ground"])
	var pal: Dictionary = GroundPalette.get_palette(pi)
	match pi:
		1:
			return (pal["sand"] as Color).lerp(Color(0.86, 0.78, 0.60), 0.45)
		2:
			return (pal["sand"] as Color).lerp(Color(0.72, 0.60, 0.40), 0.5)
		4:
			return (pal["rock"] as Color).lerp(Color(0.66, 0.56, 0.42), 0.5)
		3:
			if int(reg.get("forest", 0)) >= 40:
				return Color(0.64, 0.51, 0.36)
			return Color(0.66, 0.56, 0.40)
	return Color(0.66, 0.56, 0.40)


func _lawn(r: int) -> Color:
	var pi := int(CData.REGIONS[r]["ground"])
	var base: Color = GroundPalette.get_palette(pi)["base"]
	return base.lightened(0.18).lerp(Color(0.55, 0.72, 0.31), 0.62)


# ------------------------------------------------------------------ drawing helpers

## A polygon that is star-shaped or convex by construction (blobs, patches, hulls, rounded quads): drawn as it is.
## Polygons are batched: each is a fan from its mean point (it is star-shaped round it) added to one triangle array of per-vertex
## colours, drawn as one canvas command by `_flush_b` (every other draw call goes through `_f`, which flushes first, so the order
## of painting is kept). A fan needs no triangulation and a batch costs one command, not one per polygon.
var _bd: CanvasItem = null
var _bv := PackedVector2Array()
var _bc := PackedColorArray()
var _bi := PackedInt32Array()


func _poly(d: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
	var n := pts.size()
	if n < 3:
		return
	if d != _bd:
		_flush_b()
		_bd = d
	var m := Vector2.ZERO
	for p in pts:
		m += p
	var b := _bv.size()
	_bv.append_array(pts)
	_bv.append(m / float(n))
	var cols := PackedColorArray()
	cols.resize(n + 1)
	cols.fill(col)
	_bc.append_array(cols)
	var ix := PackedInt32Array()
	ix.resize(n * 3)
	for i in n:
		ix[i * 3] = b + i
		ix[i * 3 + 1] = b + (i + 1) % n
		ix[i * 3 + 2] = b + n
	_bi.append_array(ix)


func _flush_b() -> void:
	if _bd != null and not _bi.is_empty() and is_instance_valid(_bd):
		RenderingServer.canvas_item_add_triangle_array(_bd.get_canvas_item(), _bi, _bv, _bc)
	_bv = PackedVector2Array()
	_bc = PackedColorArray()
	_bi = PackedInt32Array()


## Flushes the batch and returns the item: `_f(d).draw_line(...)`.
func _f(d: CanvasItem) -> CanvasItem:
	_flush_b()
	return d


## A polygon from the plan or the rings (any shape): drawn only if it triangulates (once: the triangles go in as they are).
func _polyc(d: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 3:
		return
	var idx := Geometry2D.triangulate_polygon(pts)
	if idx.is_empty():
		return
	_flush_b()
	RenderingServer.canvas_item_add_triangle_array(d.get_canvas_item(), idx, pts, PackedColorArray([col]))


func _n(p: Vector2) -> float:
	return _noise.get_noise_2d(p.x, p.y)


## The footprint's outline scaled by k with a noisy edge (amp: fraction of the radius), n points.
func _blob(s: Dictionary, sc: float, k: float, amp: float, n: int, salt: float = 0.0) -> PackedVector2Array:
	var c: Vector2 = s["c"]
	var rad: PackedFloat32Array = s["rad"]
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		var u := Vector2(cos(a), sin(a))
		var rr: float = TownPlan.rad_at(rad, a) * sc * TownPlan._lvl_dir(s, u, sc) * k
		rr *= 1.0 + amp * _n(c + u * rr * 0.9 + Vector2(salt, salt * 1.7))
		pts.append(c + u * rr)
	return pts


## A small irregular patch (7 points) of radius rr.
func _patch(d: CanvasItem, c: Vector2, rr: float, col: Color, rng: RandomNumberGenerator) -> void:
	var pts := PackedVector2Array()
	var a0 := rng.randf() * TAU
	for j in 7:
		var a := a0 + TAU * float(j) / 7.0
		pts.append(c + Vector2(cos(a), sin(a)) * rr * rng.randf_range(0.65, 1.2))
	_poly(d, pts, col)


func _smooth(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	if pts.size() < 3:
		return pts
	var out := PackedVector2Array()
	for i in pts.size() - 1:
		var p0 := pts[maxi(i - 1, 0)]
		var p1 := pts[i]
		var p2 := pts[i + 1]
		var p3 := pts[mini(i + 2, pts.size() - 1)]
		var n := maxi(int(p1.distance_to(p2) / step), 1)
		for j in n:
			out.append(p1.cubic_interpolate(p2, p0, p3, float(j) / float(n)))
	out.append(pts[pts.size() - 1])
	return out


## A rectangle's corners rounded by rr (three points a corner).
func _rounded(q: PackedVector2Array, rr: float) -> PackedVector2Array:
	var o := PackedVector2Array()
	var n := q.size()
	for i in n:
		var p := q[i]
		var a := q[(i + n - 1) % n]
		var b := q[(i + 1) % n]
		var da := (a - p).normalized() * minf(rr, p.distance_to(a) * 0.4)
		var db := (b - p).normalized() * minf(rr, p.distance_to(b) * 0.4)
		o.append(p + da)
		o.append(p + (da + db) * 0.2)
		o.append(p + db)
	return o


func _line(d: CanvasItem, pts: PackedVector2Array, w: float, col: Color, edge: float, edge_col: Color) -> void:
	if pts.size() < 2:
		return
	var e := edge_col
	e.a = col.a * edge
	_f(d).draw_polyline(pts, e, w * 1.55, true)
	_f(d).draw_polyline(pts, col, w, true)


func _rect(c: Vector2, yaw: int, hw: float, hd: float, wall: bool) -> PackedVector2Array:
	var a := float(yaw) * PI * 0.25
	var ex := Vector2(cos(a), -sin(a))
	var ey := Vector2(-sin(a), -cos(a))
	var h := hw if not wall else 3.0 * TownPlan.K
	return PackedVector2Array([c - ex * h - ey * hd, c + ex * h - ey * hd, c + ex * h + ey * hd, c - ex * h + ey * hd])


## The contact halo of a piece grown by g px: its footprint rectangle (half width hw, half depth hd, turned by yaw) with
## the corners cut, an eight-sided outline.
func _halo(pos: Vector2, yaw: int, hw: float, hd: float, g: float) -> PackedVector2Array:
	var a := float(yaw) * PI * 0.25
	var ex := Vector2(cos(a), -sin(a))
	var ey := Vector2(-sin(a), -cos(a))
	var w := hw + g
	var dd := hd + g
	var cut := minf(g, minf(w, dd)) * 0.7 + 0.01
	return PackedVector2Array([pos + ex * (w - cut) - ey * dd, pos + ex * w - ey * (dd - cut), pos + ex * w + ey * (dd - cut), pos + ex * (w - cut) + ey * dd,
		pos - ex * (w - cut) + ey * dd, pos - ex * w + ey * (dd - cut), pos - ex * w - ey * (dd - cut), pos - ex * (w - cut) - ey * dd])


func _ellipse(d: CanvasItem, c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for j in 8:
		var a := TAU * float(j) / 8.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	_poly(d, pts, col)


static func _jit(col: Color, h: int) -> Color:
	var a := float((h >> 3) & 15) / 7.5 - 1.0
	var b := float((h >> 7) & 15) / 7.5 - 1.0
	var k := 1.0 + a * 0.07
	return Color(clampf(col.r * k + b * 0.018, 0.0, 1.0), clampf(col.g * k, 0.0, 1.0), clampf(col.b * k - b * 0.018, 0.0, 1.0), col.a)


## A piece's height in metres for its shadow, and whether it is a listed (as drawn) height.
func _height(nm: String, pd: Array) -> Array:
	if HEIGHT_M.has(nm):
		return [float(HEIGHT_M[nm]), true]
	for key in HEIGHT_M:
		if nm.begins_with(key):
			return [float(HEIGHT_M[key]), true]
	return [minf(float(pd[3]), 36.0), false]


## Perceived luminance of a colour.
static func lum(c: Color) -> float:
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b


## The ground colour a region's fields sit in (the palette's base: what the land beside them is made of).
static func ground_of(r: int) -> Color:
	return GroundPalette.get_palette(int(CData.REGIONS[r]["ground"]))["base"]


## A crop's tones from the ground colour under it: {furrow, row, tops, sp (metres), rw, ratio (mean luminance / the ground's)}.
## Both tones are the ground pulled towards the crop's hue and scaled so the field's mean (furrow and rows by their coverage)
## has the luminance CROPS says as a fraction of the ground's (a hash tint of up to 5 % on top).
static func crop_tones(ground: Color, rome: bool, crop: int, fh: int) -> Dictionary:
	var cd: Array = (CROPS_ROME if rome else CROPS_WEST)[crop & 3]
	var rw: float = cd[4]
	var row := _jit(ground.lerp(cd[0], 0.65), fh)
	var fur := _jit(ground.lerp(cd[1], 0.55), fh)
	var gl := maxf(lum(ground), 0.01)
	var mean := lum(fur) * (1.0 - rw) + lum(row) * rw
	var k: float = float(cd[2]) * gl / maxf(mean, 0.01) * (1.0 + (float((fh >> 3) & 15) / 7.5 - 1.0) * 0.05)
	row = Color(minf(row.r * k, 1.0), minf(row.g * k, 1.0), minf(row.b * k, 1.0))
	fur = Color(minf(fur.r * k, 1.0), minf(fur.g * k, 1.0), minf(fur.b * k, 1.0))
	var tops := row.lightened(0.18) if rw > 0.0 and not (rome and crop == 1) else row
	return {"furrow": fur, "row": row, "tops": tops, "sp": float(cd[3]), "rw": rw,
		"ratio": (lum(fur) * (1.0 - rw) + lum(row) * rw) / gl}


## A field's hash tint seed and its crop (index 0..3; missing: the old index by position).
static func field_hash(fctr: Vector2) -> int:
	return int(hash(Vector2i(int(fctr.x), int(fctr.y)))) & 0xfffff


static func field_crop(f: Dictionary) -> int:
	var fc: Vector2 = f["ctr"]
	return int(f.get("crop", int(absf(fc.x * 0.37 + fc.y * 0.11)) & 3)) & 3


## The plan's cast shadows of the pieces that are drawn at this quality (the layer skips some on Low; their ground stays bare).
static func shadow_list(plan: Dictionary, at_low: bool) -> Array:
	var out: Array = []
	for sd in plan["shadows"]:
		if TownPlan.drawn_at(str(sd[1]), sd[0], at_low):
			out.append(sd)
	return out


# ------------------------------------------------------------------ one tile

func _paint_tile(d: Node2D, r: int) -> void:
	if not _tiles.has(r) or not (_tiles[r] as Dictionary).has("entry"):
		return
	var t0 := Time.get_ticks_usec()
	var tl := t0
	var e: Array = _tiles[r]["entry"]
	var plan: Dictionary = e[0]
	var s: Dictionary = e[1]
	var lawn: Color = e[3]
	var soil: Color = e[4]
	var ring_trees: Array = e[5]
	var rome: bool = e[6] == "rome"
	var tile_rect: Rect2 = _tiles[r]["rect"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 9173 * (r + 5)
	var style: String = plan["style"]
	var c: Vector2 = s["c"]
	var sc: float = plan["sc"]
	var lvl := int(plan.get("lvl", 1))
	var kk := TownPlan.K
	var native := style == "native" or style == "maya"
	var earth_c := soil if style != "maya" else STONE.lerp(soil, 0.3)
	var street_c := earth_c.lightened(0.13) if not native else earth_c.lightened(0.05)
	var verge_c := earth_c.darkened(0.12)
	var tufts := PackedVector2Array()
	var tuft_cols := PackedColorArray()
	var nb := 56 if not low else 32   # (points of a blob: Low draws coarser ones)
	# 1 the cleared ground: lawn with a broken edge (the forest keeps off), and the unused field sites as meadow
	var lc := lawn
	lc.a = 0.36
	_poly(d, _blob(s, 1.0, 1.28, 0.16, nb, 3.0), lc)
	lc.a = 0.46
	_poly(d, _blob(s, 1.0, 1.1, 0.13, nb, 7.0), lc)
	var used: Array = plan["fields"]
	for fd in s["fields"]:
		var f: Dictionary = fd
		if used.has(f):
			continue
		var mc := lawn.lightened(0.05)
		mc.a = 0.5
		_poly(d, _rounded(f["quad"], 3.0), mc)
	# 2 packed earth under the town: dense in the middle and along the streets, scuffed and worn into grass at the edge
	var ec := earth_c
	ec.a = 0.9
	_poly(d, _blob(s, sc, 0.84, 0.10, nb + 8, 11.0), ec)
	var wear := earth_c
	wear.a = 0.55
	_poly(d, _blob(s, sc, 1.0, 0.16, nb + 8, 23.0), wear)
	var nscuff := 70 if not low else 20
	for i in nscuff:
		var a := rng.randf() * TAU
		var tt := rng.randf_range(0.55, 1.28)
		var p := c + Vector2(cos(a), sin(a)) * TownPlan.rad_at(s["rad"], a) * sc * tt
		if rng.randf() > 1.0 - smoothstep(0.8, 1.3, tt) * 0.85:
			continue
		var col := _jit(earth_c, rng.randi())
		col.a = rng.randf_range(0.4, 0.75)
		_patch(d, p, rng.randf_range(1.3, 3.4), col, rng)
	for i in nscuff:   # worn grass breaking through the earth
		var a := rng.randf() * TAU
		var tt := rng.randf_range(0.5, 0.98)
		if rng.randf() > smoothstep(0.5, 0.98, tt):
			continue
		var gc := lawn.lerp(earth_c, 0.25)
		gc.a = rng.randf_range(0.4, 0.65)
		_patch(d, c + Vector2(cos(a), sin(a)) * TownPlan.rad_at(s["rad"], a) * sc * tt, rng.randf_range(1.2, 3.0), gc, rng)
	if not low:
		for i in 55:
			var a := rng.randf() * TAU
			var tt := rng.randf_range(0.6, 1.2)
			var p := c + Vector2(cos(a), sin(a)) * TownPlan.rad_at(s["rad"], a) * sc * tt
			var gcol := lawn.darkened(0.18)
			gcol.a = 0.6
			for b in 3:
				var bo := Vector2(float(b - 1) * 0.7, 0.0)
				tufts.append(p + bo)
				tufts.append(p + bo + Vector2(float(b - 1) * 0.5, -1.3 - rng.randf() * 0.8))
				tuft_cols.append(gcol)
	tl = _lap("ground", tl)
	# earth round every piece that stands on the ground (a house at the edge still stands on packed earth)
	var halos: Array = []
	var hid: Array = plan.get("hidden", [])
	for it in plan["items"]:
		var nm0: String = it[1]
		if nm0.begins_with("ship_") or nm0.begins_with("pier") or nm0 == "slipway" or nm0.begins_with("camp_") or (hid.has(it[0]) and (nm0 == "fort" or nm0 == "harbour_fort")):
			continue
		var pd0: Array = TownPlan.pd_of(nm0)
		if pd0.is_empty() or float(pd0[1]) <= 0.0 or float(pd0[2]) <= 0.0:
			continue
		if not TownPlan.drawn_at(nm0, it[0], low):   # (a piece the layer does not draw leaves no lot, line or shadow)
			continue
		halos.append([it[0], int(it[2]), float(pd0[1]) * kk, float(pd0[2]) * kk, nm0])
		if nm0.begins_with("house") or nm0 == "mansion" or nm0.begins_with("adobe"):
			var hc := earth_c
			hc.a = 0.55
			_poly(d, _halo(it[0], int(it[2]), float(pd0[1]) * kk, float(pd0[2]) * kk, 2.2 * kk), hc)
	tl = _lap("halos", tl)
	# 3 fields, orchards, hedges
	var rome_c := rome
	var ground := ground_of(r)
	var sprites: Array = []   # positions of the orchard tree sprites the layer draws (High)
	if not low:
		for it in plan["items"]:
			if str(it[1]) == "orange":
				sprites.append(it[0])
	# bare lanes: where two plots face each other the 1.5 m gap between them is trodden earth
	var hedge_segs := PackedVector2Array()
	var hedge_cols := PackedColorArray()
	var lip_segs := PackedVector2Array()
	var lane := earth_c
	lane.a = 0.8
	var nu := used.size()
	var u_c := PackedVector2Array()
	var u_row := PackedVector2Array()
	var u_hl := PackedFloat32Array()
	var u_hw := PackedFloat32Array()
	for fd in used:
		u_c.append((fd as Dictionary)["ctr"])
		u_row.append((fd as Dictionary)["row"])
		u_hl.append((fd as Dictionary)["hl"])
		u_hw.append((fd as Dictionary)["hw"])
	for i in nu:
		var fq := u_c[i]
		var frow := u_row[i]
		var fnr := Vector2(-frow.y, frow.x)
		var fhl := u_hl[i]
		var fhw := u_hw[i]
		var ext0 := 0.0
		var ext1 := 0.0
		var ext2 := 0.0
		var ext3 := 0.0
		for j in nu:
			if j == i:
				continue
			var dv := u_c[j] - fq
			var reach := fhl + u_hl[j] + 4.0 * kk
			if dv.length_squared() > reach * reach:
				continue
			var al := dv.dot(frow)
			var an := dv.dot(fnr)
			if absf(an) < fhw * 0.5 + u_hw[j] * 0.5 and absf(al) > fhl and absf(al) - fhl - u_hl[j] < 2.5 * kk:
				if al > 0.0:
					ext0 = 0.9 * kk
				else:
					ext1 = 0.9 * kk
			elif absf(al) < fhl * 0.5 + u_hl[j] * 0.5 and absf(an) > fhw and absf(an) - fhw - u_hw[j] < 2.5 * kk:
				if an > 0.0:
					ext2 = 0.9 * kk
				else:
					ext3 = 0.9 * kk
		if ext0 + ext1 + ext2 + ext3 > 0.0:
			_poly(d, PackedVector2Array([fq - frow * (fhl + ext1) - fnr * (fhw + ext3), fq + frow * (fhl + ext0) - fnr * (fhw + ext3),
				fq + frow * (fhl + ext0) + fnr * (fhw + ext2), fq - frow * (fhl + ext1) + fnr * (fhw + ext2)]), lane)
	for fd in used:
		var f2: Dictionary = fd
		var quad: PackedVector2Array = f2["quad"]
		var fctr: Vector2 = f2["ctr"]
		var row: Vector2 = f2["row"]
		var nrm := Vector2(-row.y, row.x)
		var hl: float = f2["hl"]
		var hw: float = f2["hw"]
		var fh := int(hash(Vector2i(int(fctr.x), int(fctr.y)))) & 0xfffff
		var crop := int(f2.get("crop", int(absf(fctr.x * 0.37 + fctr.y * 0.11)) & 3)) & 3
		var rq := _rounded(quad, 3.2)
		var sh := SHADOW
		sh.a = 0.10
		var qs := PackedVector2Array()
		for q in rq:
			qs.append(q + Vector2(1.0, 1.2))
		_poly(d, qs, sh)
		var fmean := ground
		if bool(f2["orchard"]):
			var floor_c := lawn.lightened(0.02) if not rome_c else Color(0.58, 0.55, 0.36)
			floor_c = _jit(floor_c, fh)
			floor_c.a = 0.97
			_poly(d, rq, floor_c)
			var has_sprites := false
			for sp0 in sprites:
				if Geometry2D.is_point_in_polygon(sp0, quad):
					has_sprites = true
					break
			if has_sprites:
				fmean = floor_c   # (the sprites' own shadows come from the plan's list below)
			else:
				# no tree sprites here (Low, or past the plan's three orchards): rows of round crowns with their own small shadows
				var cc: Color = Color(0.45, 0.52, 0.38) if rome_c else Color(0.27, 0.48, 0.22)
				cc = _jit(cc, fh >> 2)
				var step := 7.0
				var nx := maxi(int(hl * 2.0 / step), 1)
				var ny := maxi(int(hw * 2.0 / step), 1)
				for iy in ny:
					for ix in nx:
						var off_u := (float(ix) + 0.5) / float(nx) * 2.0 - 1.0
						var off_v := (float(iy) + 0.5) / float(ny) * 2.0 - 1.0
						var cp := fctr + row * off_u * hl * 0.9 + nrm * off_v * hw * 0.88
						var cr := 2.3 + float((ix * 7 + iy * 3 + fh) & 3) * 0.12
						var shc := SHADOW
						shc.a = 0.32
						_ellipse(d, cp + TownPlan.SHADOW_DIR * cr * 0.9, cr * 0.95, cr * 0.8, shc)
						_ellipse(d, cp, cr, cr, cc.darkened(0.12))   # (batched polygons: no command a circle)
						_ellipse(d, cp - Vector2(0.4, 0.5), cr * 0.78, cr * 0.78, cc)
						if not low:
							_ellipse(d, cp - Vector2(0.8, 0.9), cr * 0.38, cr * 0.38, cc.lightened(0.16))
				fmean = floor_c.lerp(cc, 0.55)
		else:
			var tn: Dictionary = crop_tones(ground, rome_c, crop, fh)
			var furrow: Color = tn["furrow"]
			var rowc: Color = tn["row"]
			var topc: Color = tn["tops"]
			var spm: float = float(tn["sp"]) * (1.0 if not low else 1.5)
			var rw: float = tn["rw"]
			fmean = furrow.lerp(rowc, rw)
			furrow.a = 0.97
			_poly(d, rq, furrow)
			if rw > 0.0:
				var sp := spm * kk
				var nl := maxi(int(hw * 2.0 / sp), 2)
				var rows := PackedVector2Array()
				var tops := PackedVector2Array()
				for k in nl:
					var off := (float(k) + 0.5) / float(nl) * 2.0 - 1.0
					var a1 := fctr + nrm * off * hw * 0.93 - row * hl * 0.93
					var a2 := fctr + nrm * off * hw * 0.93 + row * hl * 0.93
					rows.append(a1)
					rows.append(a2)
					tops.append(a1 + row * 0.8)
					tops.append(a2 - row * 0.8)
				rowc.a = 1.0
				_f(d).draw_multiline(rows, rowc, maxf(sp * rw, 0.8))
				if topc != rowc and not low:
					topc.a = 0.9
					_f(d).draw_multiline(tops, topc, maxf(sp * rw * 0.32, 0.4))
			else:
				# pasture: a few dots (stock)
				var dot := Color(0.82, 0.80, 0.72, 0.95) if (fh & 1) == 0 else Color(0.30, 0.24, 0.18, 0.9)
				for k in 5:
					var pp := fctr + row * rng.randf_range(-0.8, 0.8) * hl + nrm * rng.randf_range(-0.8, 0.8) * hw
					_f(d).draw_circle(pp, 0.75, dot)
					_f(d).draw_circle(pp + Vector2(0.9, 0.2), 0.6, dot)
		# a thin hedge in the field's own tone, a little darker (never a black outline)
		var hedge := fmean.darkened(0.28)
		hedge.a = 0.6
		for hi in rq.size():
			var ha := rq[hi]
			var hb := rq[(hi + 1) % rq.size()]
			hedge_segs.append(ha)
			hedge_segs.append(hb)
			hedge_cols.append(hedge)
			lip_segs.append(ha)
			lip_segs.append(hb)
	if not lip_segs.is_empty():   # (the hedges of all the fields in two commands)
		_f(d).draw_multiline(lip_segs, Color(0.70, 0.74, 0.46, 0.10), 1.8)
		d.draw_multiline_colors(hedge_segs, hedge_cols, 0.6)
	tl = _lap("fields", tl)
	# 4 the tracks the layout made (a farmstead's, the roads' into the town, a walled town's round the wall to its gate), as paired wheel ruts
	for trk in plan.get("tracks", s.get("tracks", [])):
		var trl: PackedVector2Array = _smooth(trk, 4.0)
		if trl.size() < 2:
			continue
		var nseg := trl.size()
		var strip := PackedColorArray()
		var ruts_a := PackedVector2Array()
		var ruts_b := PackedVector2Array()
		var rc_a := PackedColorArray()
		var len_total := 0.0
		for i in nseg - 1:
			len_total += trl[i].distance_to(trl[i + 1])
		var acc := 0.0
		for i in nseg:
			if i > 0:
				acc += trl[i].distance_to(trl[i - 1])
			var tt := acc / maxf(len_total, 1.0)
			var nv := (trl[mini(i + 1, nseg - 1)] - trl[maxi(i - 1, 0)]).normalized()
			nv = Vector2(-nv.y, nv.x)
			var edge_d := minf(minf(trl[i].x - tile_rect.position.x, tile_rect.end.x - trl[i].x), minf(trl[i].y - tile_rect.position.y, tile_rect.end.y - trl[i].y))
			var fade := clampf(edge_d / 12.0, 0.0, 1.0) * (1.0 - smoothstep(0.55, 1.0, tt) * 0.7) * smoothstep(0.0, 0.12, tt)
			var sc_c := earth_c
			sc_c.a = 0.55 * fade
			strip.append(sc_c)
			var rcol := verge_c.darkened(0.12)
			rcol.a = 0.7 * fade
			rc_a.append(rcol)
			ruts_a.append(trl[i] + nv * 1.15)
			ruts_b.append(trl[i] - nv * 1.15)
		_f(d).draw_polyline_colors(trl, strip, 3.6, true)
		_f(d).draw_polyline_colors(ruts_a, rc_a, 0.55, true)
		_f(d).draw_polyline_colors(ruts_b, rc_a, 0.55, true)
	tl = _lap("tracks", tl)
	# 5 streets (a shade paler, a darker verge) and the plaza (paved from level 2)
	var sw := 4.2 if not native else 3.2
	var sc2 := street_c
	sc2.a = 0.95
	var vc := verge_c
	vc.a = 0.5
	for st in plan["streets"]:
		var sp2: PackedVector2Array = st
		if sp2.size() >= 2:
			_f(d).draw_polyline(sp2, vc, sw * 1.9, true)
	for st in plan["streets"]:
		var sp3: PackedVector2Array = st
		if sp3.size() >= 2:
			_f(d).draw_polyline(sp3, sc2, sw, true)
	var pr := 6.5 * kk if style != "maya" else 20.0 * kk
	var paved := lvl >= 2 or style == "maya" or style == "roman"
	var plz := PLAZA if paved else street_c
	if style == "native":
		plz = earth_c.darkened(0.03)
	plz.a = 0.97
	var ringp := PackedVector2Array()
	var ringo := PackedVector2Array()
	for j in 24:
		var a := TAU * float(j) / 24.0
		var u := Vector2(cos(a), sin(a))
		var rr := pr * (1.0 + 0.09 * _n(c + u * pr * 0.8))
		ringp.append(c + u * rr)
		ringo.append(c + u * rr * 1.12)
	var pedge := verge_c
	pedge.a = 0.45
	_poly(d, ringo, pedge)
	_poly(d, ringp, plz)
	if paved:
		var joints := PackedVector2Array()
		var jc := plz.darkened(0.16)
		jc.a = 0.35
		var g0 := -pr
		while g0 < pr:
			var hx := sqrt(maxf(pr * pr - g0 * g0, 0.0)) * 0.92
			joints.append(c + Vector2(g0, -hx))
			joints.append(c + Vector2(g0, hx))
			joints.append(c + Vector2(-hx, g0))
			joints.append(c + Vector2(hx, g0))
			g0 += 1.9
		_f(d).draw_multiline(joints, jc, 0.35)
	tl = _lap("streets", tl)
	# 6 the harbour: a stone quay strip and a sand apron
	var ql: PackedVector2Array = plan["quay"]
	if ql.size() >= 2:
		var apron := STONE
		apron.a = 0.92
		_line(d, ql, 7.0, apron, 0.5, STONE.darkened(0.35))
	# 7a the parade ground inside a star fort
	var wrings: Array = plan.get("wrings", [])
	var pc := Color(0.62, 0.56, 0.44, 0.92)
	for wr in wrings:
		if wr.has("parade"):
			_polyc(d, wr["parade"], pc)
	tl = _lap("harbour", tl)
	# 7b contact: a tight dark line where each piece meets the ground and a short soft halo
	var halo := SHADOW
	halo.a = 0.18
	for h in halos:
		_poly(d, _halo(h[0], int(h[1]), float(h[2]), float(h[3]), 0.5 * kk), halo)
		_poly(d, _halo(h[0], int(h[1]), float(h[2]), float(h[3]), 0.2 * kk), halo)
	var foot_line := SHADOW
	foot_line.a = 0.42
	var foot_segs := PackedVector2Array()
	for h in halos:
		var nmh: String = h[4]
		if nmh.begins_with("tree") or nmh.begins_with("palm") or nmh == "orange":
			continue
		var rp := _halo(h[0], int(h[1]), float(h[2]), float(h[3]), 0.0)
		for k in rp.size():
			foot_segs.append(rp[k])
			foot_segs.append(rp[(k + 1) % rp.size()])
	if not foot_segs.is_empty():   # (every footprint's outline in one command)
		_f(d).draw_multiline(foot_segs, foot_line, 0.7)
	var fa := SHADOW
	fa.a = 0.17
	for g: float in [0.3, 0.7, 1.1]:
		for wr in wrings:
			for pg in TownRing.foot_polys(wr, g * kk):
				_polyc(d, pg, fa)
	tl = _lap("contact", tl)
	# 7c cast shadows (south-east, the light is north-west) from the view's own heights: dense at the foot, fading with length
	var sh2r := SHADOW
	sh2r.a = 0.30
	for wr in wrings:
		for pg in TownRing.shadow_polys(wr, TownPlan.SHADOW_DIR):
			_polyc(d, pg, sh2r)
	for sd in shadow_list(plan, low):
		var nm: String = sd[1]
		var pd: Array = TownPlan.pd_of(nm)
		var pos: Vector2 = sd[0]
		var yaw: int = sd[2]
		var wall: bool = float(pd[0]) == 0.0 and float(pd[1]) >= 2.0 and (nm.ends_with("_wall") or nm.ends_with("_gate"))
		var round_p: bool = nm.begins_with("tree") or nm.begins_with("palm") or nm == "orange" or nm.ends_with("tower") or nm.ends_with("post") or nm == "lighthouse" or nm == "bast_point"
		var hw := float(pd[1]) * kk
		var hd := float(pd[2]) * kk
		var ht: Array = _height(nm, pd)
		var slen := float(ht[0]) * kk * (SHADOW_LEN if bool(ht[1]) else SHADOW_LEN_OLD)
		if round_p:
			var sh3 := SHADOW
			sh3.a = 0.30
			var pts := PackedVector2Array()
			var tip := pos + TownPlan.SHADOW_DIR * slen
			for j in 12:
				var a := TAU * float(j) / 12.0
				pts.append(pos + Vector2(cos(a), sin(a)) * hd * 0.8)
				pts.append(tip + Vector2(cos(a), sin(a)) * hd * 0.55)
			_poly(d, Geometry2D.convex_hull(pts), sh3)
			continue
		var base := _rect(pos, yaw, hw, hd, wall)
		# four stacked hulls from the full length down to the foot: about 0.45 dark at the foot, 0.14 at the tip
		for fk: float in [1.0, 0.7, 0.45, 0.22]:
			var all := PackedVector2Array()
			for q in base:
				all.append(q)
				all.append(q + TownPlan.SHADOW_DIR * slen * fk)
			var sa := SHADOW
			sa.a = 0.14 if bool(ht[1]) else 0.13
			_poly(d, Geometry2D.convex_hull(all), sa)
	# the ring trees' cast shadows (the town's own trees, drawn by the town layer)
	var ts := SHADOW
	ts.a = 0.30
	for tr2 in ring_trees:
		_tree_shadow(d, tr2, ts)
	if not tufts.is_empty():
		_f(d).draw_multiline_colors(tufts, tuft_cols, 0.5)
	tl = _lap("shadows", tl)
	_flush_b()
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	last_ms = ms
	total_ms += ms
	_avg_ms = lerpf(_avg_ms, ms, 0.2)
	worst_batch_ms = maxf(worst_batch_ms, ms)
	paints[r] = int(paints.get(r, 0)) + 1


func _lap(nm: String, t_prev: int) -> int:
	var now := Time.get_ticks_usec()
	sect_ms[nm] = float(sect_ms.get(nm, 0.0)) + float(now - t_prev) / 1000.0
	return now


func _tree_shadow(d: CanvasItem, t: Array, col: Color) -> void:
	var rad := float(t[4])
	var kind := int(t[2])
	var slen := rad * (1.5 if kind == 1 or kind == 3 else 1.1)
	var c0 := Vector2(float(t[0]), float(t[1])) + TownPlan.SHADOW_DIR * slen * 0.8
	_ellipse(d, c0, rad * (0.8 if kind != 3 else 0.55), rad * 0.7, col)


## The landscape's trees and rocks: the same north-west cast shadow (soft ellipse towards the south-east), whole map.
func _paint_shade() -> void:
	var ts := SHADOW
	ts.a = 0.30
	for t in _trees:
		_tree_shadow(_shade_drawer, t, ts)
	var rs := SHADOW
	rs.a = 0.26
	for sp in _specks:
		var rr := float(sp[3]) * (1.0 if bool(sp[2]) else 0.8)
		var c0 := Vector2(float(sp[0]), float(sp[1])) + TownPlan.SHADOW_DIR * rr * 0.8
		_ellipse(_shade_drawer, c0, rr * 1.2, rr * 0.8, rs)
	_flush_b()
