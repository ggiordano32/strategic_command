extends Node2D
## Campaign map, world layer (map pixels; the camera pans and zooms it):
## sea, land, territories tinted by owner, borders, land routes and sea lanes,
## and the highlighted destinations of the selected army. Markers and text
## are drawn by map_overlay.gd in screen space so they stay crisp and sized
## for touch at any zoom.
##
## State version 6: the selected army's reach this turn is a filled
## translucent area with a smoothed outline (cells from CRules.reach6; next
## turn's a dashed outline); land routes are gone (armies walk the grid),
## sea lanes join the port cells. Roads, rivers and hills (2026-10-09, from
## the grid the rules read): hill / ridge cells a faint chevron each (two
## for a ridge), rivers blue lines (map_geo.gd's lines: an orthogonal step
## is a river edge exactly when it crosses one), a ford stepping stones
## across the river and a bridge a deck over it, both where the crossing's
## step meets the line, roads thin tan lines through their cells' centres.

const ZProf := preload("res://game/campaign/zprof.gd")
const Quality := preload("res://game/quality.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const GroundPalette := preload("res://game/ground_palette.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const Landscape := preload("res://game/campaign/landscape.gd")
const CLanes := preload("res://campaign/clanes.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const GeoFields := preload("res://game/campaign/geo_fields.gd")
const WATER_SHADER := preload("res://game/campaign/water.gdshader")
const SeaWaves := preload("res://game/campaign/sea_waves.gd")
const InkLines := preload("res://game/campaign/ink_lines.gd")
const Ferries := preload("res://game/campaign/ferries.gd")

const SEA := Color(0.13, 0.25, 0.34)
const SEA_SHALLOW := Color(0.22, 0.38, 0.47)
const LAND := Color(0.80, 0.76, 0.62)
const COAST := Color(0.09, 0.11, 0.10, 0.92)
const TINT := 0.55         # owner colour over the region's ground
const GROUND_LIFT := 0.36  # the battle palettes are darker than a map should be
## Lines and highlights, shared with the map key (map_key.gd draws its
## samples with the painters below). Widths are screen px (times lw).
const COL_SEA_LANE := Color(0.75, 0.9, 1.0, 0.32)
const SEA_LANE_DASH := 3.0
const COL_ROUTE := Color(0.25, 0.18, 0.1, 0.55)   # versions 1-5: land routes
const ROUTE_DASH := 7.0
const LANE_W := 1.25
const COL_REACH := Color(1.0, 0.98, 0.85, 0.36)    # version 6: reach this turn (fill)
const COL_REACH_EDGE := Color(1, 0.95, 0.6, 0.95)
const COL_REACH_NEXT := Color(1, 1, 0.9, 0.7)     # ... next turn (dashed outline)
const REACH_NEXT_W := 2.0
const REACH_NEXT_DASH := 7.0                       # dash and gap, screen px
const OWNER_EDGE_A := 0.85                         # owner band inside each territory
const OWNER_EDGE_W := 3.5
const COL_BLOCKED := Color(0.1, 0.1, 0.1, 0.32)    # version 5: a neighbour it cannot enter
const COL_BLOCKED_EDGE := Color(0.15, 0.15, 0.15, 0.85)
## Roads, rivers and hills (version 6). Widths are screen px (times lw).
const COL_RIVER := Color(0.22, 0.46, 0.78, 0.95)
const RIVER_W := 2.4
const COL_ROAD := Color(0.55, 0.4, 0.22, 0.85)
const ROAD_W := 1.7
## The table style paints roads as dirt tracks (a soft-edged ochre ribbon, broken by the towns) and the sea
## lanes as pale dashed curves (2026-10-22).
const COL_TRACK := Color(0.50, 0.36, 0.17)
const TRACK_CORE_W := 2.4
const TRACK_EDGE_W := 4.6
const ROAD_WAVER := 2.0           # map px, the most a road vertex is moved by hand
const TRACK_GAP_VILLAGE := 8.0     # map px cleared round a settlement's centre
const TRACK_GAP_TOWN := 11.0
const TRACK_GAP_CITY := 14.0
const COL_LANE_TABLE := Color(0.93, 0.97, 1.0, 0.38)
const COL_FERRY := Color(1.0, 0.93, 0.7, 0.9)         # the ferry lanes (ferries.gd): short dashes, a warmer cream
const COL_FERRY_TABLE := Color(1.0, 0.92, 0.72, 0.88)
const LANE_TABLE_DASH := 6.0
const LANE_TABLE_GAP := 5.0
const LANE_TABLE_W := 1.5
## Rhumb lines (visual pass part 2): in the Terrain view of the table style the sea lanes are faint chart lines,
## thin and long-dashed; the Political view keeps the LANE_TABLE_* look above.
const COL_RHUMB := Color(0.93, 0.97, 1.0, 0.35)
const RHUMB_DASH := 16.0
const RHUMB_GAP := 9.0
const RHUMB_W := 1.0
const LANE_DASH := 4.0
const LANE_GAP := 3.5
const COL_HILL := Color(0.25, 0.18, 0.08, 0.2)
const COL_RIDGE := Color(0.2, 0.13, 0.05, 0.3)
## Relief shading (2026-10-10): an elevation field from the grid (ridge 2,
## hill 1, else 0), blurred, lit from the north-west, baked once into an
## image of the grid's size and drawn bilinear over the land fill.
const SHADE_BLUR := 2          # box blur radius in samples (2 old cells' worth on the grid: x CGrid.s()), applied twice
const SHADE_SLOPE := 3.0       # slope gain
const SHADE_ALPHA := 0.5       # opacity of the shade at full slope
const SHADE_HEIGHT_A := 0.10   # opacity of the warm height tint per elevation unit
const SHADE_LIGHT := Color(1.0, 0.96, 0.8)
const SHADE_DARK := Color(0.12, 0.08, 0.1)
const SHADE_TINT := Color(1.0, 0.9, 0.62)
const HILL_W := 1.2
const COL_FORD := Color(0.93, 0.9, 0.8, 1.0)
const COL_BRIDGE := Color(0.45, 0.3, 0.15, 1.0)

## Terrain view (2026-10-10): the land is its ground (landscape.gd: palette
## texture, peaks, domes, trees, speckles) with the owner a translucent tint;
## Political is the older look (region fills in owner colour, hatch marks).
## A view preference in user://settings.cfg [map] terrain (never in the
## state); "--map-view=political|terrain" on the command line overrides it
## for the session without saving.
const SETTINGS := "user://settings.cfg"
const TERRAIN_TINT := 0.30   # owner colour alpha over the ground
const COL_BANK_GREEN := Color(0.30, 0.52, 0.26, 0.30)
const BANK_GREEN_W := 11.0
const BANK_W := 4.8
static var terrain_view := true
## The sea (2026-10-13, water.gdshader): a narrow depth tint, contour lines, waves lit as a normal map, surf
## foam on wind-exposed coasts and an advected current texture; "low" keeps the depth tint and contour
## lines only (sea_waves.gd is the waves' CPU twin). A view preference in user://settings.cfg [map] water = low | high
## ("--map-water=low|high" overrides it for the session).
static var water_high := true
## The map style (2026-10-14): "table" (miniature diorama: posterised hillshade bands with ink contours, a brighter
## palette, clean banded sea, a softer owner wash with a stronger border; table_land.gdshader, table_frame.gd)
## or "relief" (the hillshaded relief of 2026-10-10). A view preference in user://settings.cfg [map] style =
## auto | table | relief (auto: table for both packs since 2026-11-26; relief stays a choice in Settings); "--map-style=table|relief" overrides it.
const TABLE_LAND_SHADER := preload("res://game/campaign/table_land.gdshader")
const TOWN_GROUND_SHADER := preload("res://game/campaign/town_ground.gdshader")
const MapLook := preload("res://game/campaign/map_look.gd")
const TABLE_TINT := 0.15      # the owner wash over the land in the table style
const TABLE_EDGE_W := 3.6
const TABLE_BORDER := Color(0.12, 0.08, 0.05, 0.5)
static var style_pref := "auto"
static var _elev_tex: ImageTexture = null
static var _elev_gen := -1
var _table: Node2D = null
var _ground: MeshInstance2D = null
var _pulse_node: Node2D = null
## Beaches and cliffs along the coast (2026-10-22): a coast cell a fleet may land on (CFleet.land_ok's geometric part:
## land with open sea beside it) gets a sand strip on the land side of the coastline, any other coast cell (water
## beside it that no fleet sails: a lagoon, a lake) a dark rock line with hatch ticks. Widths are screen px (times lw).
const COL_SAND := Color(0.93, 0.84, 0.58)
const COL_FOAM := Color(1.0, 1.0, 1.0)
const COL_ROCK := Color(0.16, 0.14, 0.13)
const COL_ROCK_RELIEF := Color(0.05, 0.05, 0.06)
const BEACH_STEP := 4.0            # map px between the samples along the coastline
const BEACH_BAND := 1.08           # the strip's offset is rebuilt when the zoom changes by this factor
const CLIFF_TICK_GAP := 6.0        # screen px between the hatch ticks
const CLIFF_TICK_LEN := 3.8
var _reach_node: Node2D = null  # the selected army's reach (its own node: a selection does not redraw the map)
var _sel_node: Node2D = null    # the selected region's outline (over the edges, under the coast)
var _reach_rt := PackedInt32Array()      # the reach set_reach last outlined
var _union_rt := PackedInt32Array()      # ... and the union of a set's reaches
var union_fill: Array = []               # multi-select: outer outlines of where any army of the set reaches (faint)
var union_loops: Array = []
var _owners_drawn := PackedInt32Array()   # the owners the map was last drawn for (refresh_state)
var _edges: Node2D = null     # children drawn after the map's own drawing, redrawn a frame apart (see _process)
var _edges_batch: InkLines = null   # the edges' ink mesh (_edges_ink) and what it was built for
var _edges_key := ""
var _edges_band := {}               # region -> the ids of its owner band polylines in _edges_batch
var _coast_batch: InkLines = null   # the coastline, roads and rivers (_draw_coast_body)
var _coast_key := ""
var _beach_batch: InkLines = null   # the beaches and cliffs (_draw_beach_node)
var _beach_key := ""
var _ink_state := -1                # InkLines.state the lines were drawn for
var _lane_node: Node2D = null       # the sea lanes' ink (a child of the coast node: drawn right after it)
var _lane_batch: InkLines = null
var _lane_ink_key := ""
var _beach_cache := {}              # key -> InkLines (one per cliff-tick stride)
var _beach_cache_gen := -1
var _coast_node: Node2D = null
var _beach_node: Node2D = null   # the beaches and cliffs (see "beaches and cliffs")
var _beach_band := -9999         # the zoom band (and style, pack) the beach node was drawn for
var _tbl := false
var _stage := 0
var _heavy_frame := -1
static var _land_meshes: Array = []   # triangulated once: the polygons are fine now
static var _land_sz := Vector2.ZERO
static var _cell_meshes: Dictionary = {}   # region -> Array of ArrayMesh
var _water: Node2D = null
static var _pref_loaded := false
static var instance: Node2D = null

## Built once from the grid (view only): hatch segments per kind, road
## polylines, river polylines, crossing glyphs [point, step direction, kind].
static var _hill_segs: Array = []
static var _shade_tex: ImageTexture = null
static var _shade_ms := -1.0   # bake time, ms (for the record)
static var _road_lines: Array = []
static var _track_lines: Array = []   # the road lines cut open at the settlements (table style)
static var _lane_lines: Array = []    # sea lanes: smoothed polylines (map px) through the sea
static var _lane_polys := {}          # lane id -> its polyline (a lane whose curve came out empty is missing)
static var _lane_dashes: Array = []   # ... cut into dashes for this line scale / style
static var _lane_dash_key := ""
static var _river_lines: Array = []
static var _cross_marks: Array = []
## The coast dressing: runs of the coastline [kind (1 beach, 2 cliff), points (map px), inward normals], built once
## from the land polygons and the grid.
static var _coast_runs: Array = []
static var _coast_class := PackedByteArray()   # per cell: 0 not coast, 1 landing coast, 2 other coast, 255 unknown
static var _coast_drawn := PackedByteArray()   # per cell: bit 1 a beach segment was drawn, bit 2 a cliff segment
static var _beach_cell_pts: Dictionary = {}    # cell -> PackedVector2Array of its beach's coast points (map px)
static var _beach_cells := PackedInt32Array()  # the cells with a beach, ascending
static var _coast_unseen := PackedInt32Array()  # coast cells of the grid with no outline of the map within two cells
static var _coast_ms := -1.0                   # build time, ms (for the record)
static var _coast_geo_key := ""
static var _coast_geo: Array = []              # the runs offset for the zoom band: [kind, line, foam line, tick segments]
static var _gen := 0           # map_geo.gd's gen these caches belong to


## A pack switch (Geo.use_pack) invalidates the geometry caches.
static func _sync_gen() -> void:
	if _gen == Geo.gen:
		return
	_gen = Geo.gen
	_land_meshes = []
	_land_sz = Vector2.ZERO
	_cell_meshes = {}
	_hill_segs = []
	_shade_tex = null
	_road_lines = []
	_track_lines = []
	_lane_lines = []
	_lane_polys = {}
	_lane_dashes = []
	_lane_dash_key = ""
	_river_lines = []
	_cross_marks = []
	_coast_runs = []
	_coast_class = PackedByteArray()
	_coast_drawn = PackedByteArray()
	_coast_unseen = PackedInt32Array()
	_beach_cell_pts = {}
	_beach_cells = PackedInt32Array()
	_coast_geo_key = ""
	_coast_geo = []

var state: Dictionary = {}
var zoom := 1.0
## The visible part of the map (world px, set by the screen each frame).
var view_rect := Rect2()
## Regions to highlight as move destinations, and the hovered / selected region.
var targets: Array[int] = []
var attack_targets: Array[int] = []
## Neighbours the selected army cannot enter (muted, crossed out).
var blocked_targets: Array[int] = []
## State version 5: the turn the selected army reaches each target (0 this
## turn: bright; 1 next turn: dimmer; later: outline only).
var target_turns: Dictionary = {}
var selected_region := -1
var pulse := 0.0
## Version 6 reach: cells (map-pixel squares) and smoothed outlines.
var grid := false
var reach_rects: Array = []      # Rect2 per reachable cell this turn (fallback fill)
var reach_fill: Array = []       # outer outlines that triangulate (the fill)
var _reach_mesh: ArrayMesh = null   # ... their triangles, triangulated once in set_reach (not at every draw)
var _union_mesh: ArrayMesh = null   # the same for union_fill
var reach_loops: Array = []      # PackedVector2Array outlines (this turn)
var next_loops: Array = []       # ... within two turns (dashed)
var _next_dashes: Array = []     # next_loops cut into dashes (PackedVector2Array of segment pairs)
var _next_dashes_lw := -1.0      # ... for this line scale


## Set the reach (per cell: 0 this turn, 1 next turn, -1 not), or clear it
## (empty array).
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	load_view_pref()
	instance = self
	_make_water()
	_ink_state = InkLines.state
	InkLines.probe(self)   # (ink_lines.gd: until it passes, the batches replay their draw_polyline calls; see _process)


## The sea: one quad behind this node's own drawing (the land polygons cover
## it), with water.gdshader reading the coast distance field.
func _make_water() -> void:
	_water = Node2D.new()
	_water.show_behind_parent = true
	var m := ShaderMaterial.new()
	m.shader = WATER_SHADER
	var f := GeoFields.coast()
	var img := Image.create_from_data(GeoFields.fine_width(), GeoFields.fine_height(), false, Image.FORMAT_L8, f)
	m.set_shader_parameter("coast", ImageTexture.create_from_image(img))
	m.set_shader_parameter("field_px", Vector2(GeoFields.fine_width(), GeoFields.fine_height()) * GeoFields.sample_px())
	m.set_shader_parameter("hi", 1.0 if _water_hi() else 0.0)
	m.set_shader_parameter("shore", ImageTexture.create_from_image(GeoFields.shore_image()))
	m.set_shader_parameter("depth", ImageTexture.create_from_image(GeoFields.depth_image()))
	m.set_shader_parameter("wind_dir", GeoFields.wind_dir())
	m.set_shader_parameter("wind_strength", GeoFields.wind_strength())
	for i in SeaWaves.TRAINS.size():
		m.set_shader_parameter("train%d" % i, SeaWaves.TRAINS[i])
	m.set_shader_parameter("table", 1.0 if table_on() else 0.0)
	m.set_shader_parameter("wave_gain", 0.6 if table_on() else 1.0)
	m.set_shader_parameter("chart_d", _chart_tex())
	m.set_shader_parameter("chart_z", _chart_zone_tex())
	m.set_shader_parameter("chart", 1.0 if terrain_view else 0.0)
	_water.material = m
	_water.draw.connect(func(): _water.draw_rect(Rect2(Vector2(-4000, -4000), Geo.SIZE + Vector2(8000, 8000)), SEA))
	add_child(_water)
	_table = Node2D.new()
	_table.show_behind_parent = true
	_table.visible = false
	_table.draw.connect(_draw_table_land)
	add_child(_table)
	_ground = MeshInstance2D.new()   # the towns' ground tiles (town_paint.gd): over the land, under everything the map draws
	_ground.show_behind_parent = true
	_ground.visible = false
	add_child(_ground)
	_reach_node = Node2D.new()
	_reach_node.draw.connect(_draw_reach_node)
	add_child(_reach_node)
	_pulse_node = Node2D.new()
	_pulse_node.draw.connect(_draw_pulse)
	add_child(_pulse_node)
	_edges = Node2D.new()
	_edges.draw.connect(_draw_edges)
	add_child(_edges)
	_sel_node = Node2D.new()
	_sel_node.draw.connect(_draw_sel)
	add_child(_sel_node)
	_beach_node = Node2D.new()   # (under the coast node: its own redraw, only when the zoom band changes)
	_beach_node.draw.connect(_draw_beach_node)
	add_child(_beach_node)
	_coast_node = Node2D.new()
	_coast_node.draw.connect(_draw_coast)
	add_child(_coast_node)
	_lane_node = Node2D.new()
	_lane_node.draw.connect(_draw_lane_node)
	_coast_node.add_child(_lane_node)
	for nd in [_edges, _beach_node, _coast_node, _lane_node]:
		InkLines.no_cull(nd)   # (ink meshes: their vertices are codes, not positions)


## The chart sea's distance field (2026-10-27, rounded and pushed out the same day, owner): the true Euclidean
## distance from each sea sample to the nearest land in map px / 3 (L8, up to 765 px), on a grid of B x B fine
## samples (cells of about 7 map px; the baked coast field stops at about 72 px, the chart needs 420). Felzenszwalb's
## two-pass 1-D squared-distance transform (exact, so the contours around an island are circles), then two
## running-sum box blurs a side (7 cells; about a Gaussian of 2.8 cells) to round the Voronoi creases between
## islands. Linear filtering in the shaders. Once per pack.
static var _chart_cache: Texture2D = null
static var _chart_gen := -1
static var chart_build_ms := 0.0   # the last build's time (tests / notes)


static func _chart_tex() -> Texture2D:
	_sync_gen()
	if _chart_cache != null and _chart_gen == Geo.gen:
		return _chart_cache
	var t0 := Time.get_ticks_usec()
	var baked := _chart_baked("d")
	if baked != null:
		_chart_cache = baked
		_chart_gen = Geo.gen
		chart_build_ms = float(Time.get_ticks_usec() - t0) / 1000.0
		return _chart_cache
	var b := chart_build_d()
	_chart_cache = ImageTexture.create_from_image(Image.create_from_data(b.w, b.h, false, Image.FORMAT_L8, b.bytes))
	_chart_gen = Geo.gen
	chart_build_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	return _chart_cache


## The baked chart fields (2026-10-29): assets/chart/<pack>_chart_d.png / _z.png, written by tools/bake_chart.gd, with
## a sidecar <pack>_chart.json holding the key (chart_key(): a hash of LANDS, CHART, the coast field and the grid) and
## the sizes. Missing, or a stale key / size: null, and the runtime build below runs as before.
static func chart_key() -> String:
	return "%s:%d:%d:%d:%d:%d:%s" % [GeoFields.pack_key, hash(Geo.LANDS), hash(Geo.CHART), hash(GeoFields.coast()),
			GeoFields.fine_width() * 4096 + GeoFields.fine_height(), int(GeoFields.sample_px() * 100.0), str(Geo.SIZE)]


static func _chart_baked(which: String) -> Texture2D:
	var base := "res://assets/chart/%s_chart" % GeoFields.pack_key
	if not FileAccess.file_exists(base + ".json"):
		return null
	var side = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
	if not (side is Dictionary) or str(side.get("key", "")) != chart_key() or not ResourceLoader.exists("%s_%s.png" % [base, which]):
		return null
	var tex := load("%s_%s.png" % [base, which]) as Texture2D
	var sz = side.get(which, [])
	if tex == null or not (sz is Array) or sz.size() != 2 or tex.get_width() != int(sz[0]) or tex.get_height() != int(sz[1]):
		return null
	return tex


## The runtime build of the distance field: {w, h, bytes} (L8). tools/bake_chart.gd calls it too.
static func chart_build_d() -> Dictionary:
	var coast := GeoFields.coast()
	var fw := GeoFields.fine_width()
	var fh := GeoFields.fine_height()
	var B := maxi(1, int(8.0 / GeoFields.sample_px()))   # cells of at most 8 map px
	var cw := (fw + B - 1) / B
	var ch := (fh + B - 1) / B
	var cell := GeoFields.sample_px() * B   # map px per coarse cell
	var big := 1.0e9
	var f := PackedFloat32Array()
	f.resize(cw * ch)
	f.fill(big)
	for cy in ch:
		for cx in cw:
			var x1 := mini((cx + 1) * B, fw)
			var land := false
			for y in range(cy * B, mini((cy + 1) * B, fh)):
				var o := y * fw
				for x in range(cx * B, x1):
					if coast[o + x] < 128:   # land side
						land = true
						break
				if land:
					break
			if land:
				f[cy * cw + cx] = 0.0
	_edt(f, cw, ch)
	# to map px (zero on land; capped), then the blur
	var maxd := 255.0 * 3.0
	for i in cw * ch:
		f[i] = minf(sqrt(f[i]) * cell, maxd)
	var tmp := PackedFloat32Array()
	tmp.resize(cw * ch)
	for _pass in 2:
		_box_h(f, tmp, cw, ch, 3)
		_box_v(tmp, f, cw, ch, 3)
	var bytes := PackedByteArray()
	bytes.resize(cw * ch)
	for i in cw * ch:
		bytes[i] = clampi(int(f[i] / 3.0 + 0.5), 0, 255)
	return {"w": cw, "h": ch, "bytes": bytes}


## The hand-authored chart zone (Geo.CHART: polygons in [lon, lat], open ocean the chart should cover): the signed
## distance to the nearest polygon edge (inside positive), in map px clamped to +-150, L8 as (d + 150) / 300, on a grid
## of 24 map px cells (two EDTs, then two small box blurs). The shaders take chart = max(land rule, smoothstep(-75, 75, d)).
static var _zone_cache: Texture2D = null
static var _zone_gen := -1


static func _chart_zone_tex() -> Texture2D:
	_sync_gen()
	if _zone_cache != null and _zone_gen == Geo.gen:
		return _zone_cache
	var baked := _chart_baked("z")
	if baked != null:
		_zone_cache = baked
	else:
		var b := chart_build_z()
		_zone_cache = ImageTexture.create_from_image(Image.create_from_data(b.w, b.h, false, Image.FORMAT_L8, b.bytes))
	_zone_gen = Geo.gen
	return _zone_cache


## The runtime build of the zone field: {w, h, bytes} (L8).
static func chart_build_z() -> Dictionary:
	var cell := 24.0
	var cw := int(ceil(Geo.SIZE.x / cell))
	var ch := int(ceil(Geo.SIZE.y / cell))
	var inside := PackedFloat32Array()
	inside.resize(cw * ch)
	inside.fill(1.0)   # 1 = outside, 0 = inside (a source of the inside distance)
	for poly in Geo.CHART:
		var pts := PackedVector2Array()
		for q in poly:
			pts.append(Geo.project(q[0], q[1]))
		for y in ch:   # even-odd scanline at the cell centres' row
			var yy := (float(y) + 0.5) * cell
			var xs: Array = []
			for k in pts.size():
				var a := pts[k]
				var b := pts[(k + 1) % pts.size()]
				if (a.y <= yy) != (b.y <= yy):
					xs.append(a.x + (yy - a.y) / (b.y - a.y) * (b.x - a.x))
			xs.sort()
			for k in range(0, xs.size() - 1, 2):
				for x in range(maxi(0, int(ceil(xs[k] / cell - 0.5))), mini(cw, int(floor(xs[k + 1] / cell - 0.5)) + 1)):
					inside[y * cw + x] = 0.0
	var outside := PackedFloat32Array()   # 0 = outside cell (a source of the outside distance)
	outside.resize(cw * ch)
	for i in cw * ch:
		outside[i] = 1.0 if inside[i] == 0.0 else 0.0
	_edt(inside, cw, ch)    # for an outside cell: squared cells to the nearest inside cell
	_edt(outside, cw, ch)   # for an inside cell: squared cells to the nearest outside cell
	var d := PackedFloat32Array()
	d.resize(cw * ch)
	for i in cw * ch:
		if inside[i] == 0.0:
			d[i] = maxf(sqrt(outside[i]) - 0.5, 0.0) * cell
		else:
			d[i] = -(maxf(sqrt(inside[i]) - 0.5, 0.0)) * cell
		d[i] = clampf(d[i], -150.0, 150.0)
	var tmp := PackedFloat32Array()
	tmp.resize(cw * ch)
	for _pass in 2:
		_box_h(d, tmp, cw, ch, 1)
		_box_v(tmp, d, cw, ch, 1)
	var bytes := PackedByteArray()
	bytes.resize(cw * ch)
	for i in cw * ch:
		bytes[i] = clampi(int((d[i] + 150.0) / 300.0 * 255.0 + 0.5), 0, 255)
	return {"w": cw, "h": ch, "bytes": bytes}


## Squared Euclidean distance (in cells) from every cell to the nearest source cell (value 0.0; any other value is
## "not a source"), in place: Felzenszwalb and Huttenlocher's two-pass 1-D transform, exact.
static func _edt(f: PackedFloat32Array, cw: int, ch: int) -> void:
	# pass 1: down each column, squared distance to the nearest land cell in it (two sweeps)
	var far := float(cw + ch)   # (no land in the column: far, squared below)
	for x in cw:
		var run := far
		for y in ch:
			var i := y * cw + x
			if f[i] == 0.0:
				run = 0.0
			else:
				run = run + 1.0   # (steps from the last land; squared below)
			f[i] = run
		run = far
		for y in range(ch - 1, -1, -1):
			var i := y * cw + x
			if f[i] == 0.0:
				run = 0.0
			else:
				run = run + 1.0
			f[i] = minf(f[i], run)
		for y in ch:
			var i := y * cw + x
			f[i] = minf(f[i], far) * minf(f[i], far)
	# pass 2: along each row, the lower envelope of parabolas (Felzenszwalb and Huttenlocher)
	var v := PackedInt32Array()
	v.resize(cw)
	var z := PackedFloat32Array()
	z.resize(cw + 1)
	var g := PackedFloat32Array()
	g.resize(cw)
	for y in ch:
		var o := y * cw
		var k := 0
		v[0] = 0
		z[0] = -1.0e30
		z[1] = 1.0e30
		for q in range(1, cw):
			var fq := f[o + q] + float(q * q)
			var s := 0.0
			while true:
				var p := v[k]
				s = (fq - (f[o + p] + float(p * p))) / float(2 * (q - p))
				if s <= z[k]:
					k -= 1   # (z[0] is -inf: k never goes below 0)
				else:
					break
			k += 1
			v[k] = q
			z[k] = s
			z[k + 1] = 1.0e30
		k = 0
		for q in cw:
			while z[k + 1] < float(q):
				k += 1
			var dq := q - v[k]
			g[q] = f[o + v[k]] + float(dq * dq)
		for q in cw:
			f[o + q] = g[q]


## A box blur of radius r along the rows (running sum, edges clamped), src -> dst.
static func _box_h(src: PackedFloat32Array, dst: PackedFloat32Array, w: int, h: int, r: int) -> void:
	var inv := 1.0 / float(2 * r + 1)
	for y in h:
		var o := y * w
		var acc := src[o] * float(r + 1)
		for i in range(1, r):
			acc += src[o + mini(i, w - 1)]
		for x in w:
			acc += src[o + mini(x + r, w - 1)]
			dst[o + x] = acc * inv
			acc -= src[o + maxi(x - r, 0)]


## The same down the columns.
static func _box_v(src: PackedFloat32Array, dst: PackedFloat32Array, w: int, h: int, r: int) -> void:
	var inv := 1.0 / float(2 * r + 1)
	for x in w:
		var acc := src[x] * float(r + 1)
		for i in range(1, r):
			acc += src[mini(i, h - 1) * w + x]
		for y in h:
			acc += src[mini(y + r, h - 1) * w + x]
			dst[y * w + x] = acc * inv
			acc -= src[maxi(y - r, 0) * w + x]


## The style changed: the sea's uniforms, the land node, a redraw.
func _sync_style() -> void:
	var m := _water.material as ShaderMaterial
	m.set_shader_parameter("table", 1.0 if table_on() else 0.0)
	m.set_shader_parameter("wave_gain", 0.6 if table_on() else 1.0)
	if (Landscape.clear_towns != table_on() or Landscape.models != (table_on() and not Quality.is_low())) and Landscape.tree_count > 0:
		Landscape.clear_towns = table_on()
		Landscape.models = table_on() and not Quality.is_low()
		Landscape.rebake_glyphs()
	queue_redraw()


## The painted ground of the towns (town_paint.gd): the tiles' atlas, drawn over the land by one mesh (town_ground.gdshader,
## through the land's own light), and the landscape trees' shadows (`shade`, whole map) the land shader reads.
static var _town_shade_tex: Texture2D = null
static var _town_shade_size := Vector2.ONE
static var _ground_paint: Node = null


func set_town_paint(paint: Node, size: Vector2) -> void:
	_town_shade_tex = paint.shade_texture()
	_town_shade_size = size
	_ground_paint = paint
	if _table != null and _table.material != null:
		_apply_town_shade(_table.material as ShaderMaterial)
	_sync_ground()


static func _apply_town_shade(m: ShaderMaterial) -> void:
	m.set_shader_parameter("shade", _town_shade_tex)
	m.set_shader_parameter("shade_px", _town_shade_size)
	m.set_shader_parameter("shade_on", 1.0 if _town_shade_tex != null else 0.0)


## The coast field (128 + signed km) and the world px of the field: the tiles clip themselves to the land by it.
func coast_texture() -> Texture2D:
	return (_water.material as ShaderMaterial).get_shader_parameter("coast") if _water != null else null


func coast_field_px() -> Vector2:
	return Vector2(GeoFields.fine_width(), GeoFields.fine_height()) * GeoFields.sample_px()


## Hand the ground node the atlas and the mesh of the tiles (after every bake: the mesh is remade when the layout changes).
func _sync_ground() -> void:
	if _ground == null or _ground_paint == null or _table == null or _table.material == null:
		return
	var m := _ground.material as ShaderMaterial
	var mt := _table.material as ShaderMaterial
	if m == null:
		m = ShaderMaterial.new()
		m.shader = TOWN_GROUND_SHADER
		for nm in ["ground", "elev", "coast", "field_px", "elev_texel", "sample_m", "ground_px"]:
			m.set_shader_parameter(nm, mt.get_shader_parameter(nm))
		MapLook.apply(m)
		_ground.material = m
	_apply_town_shade(m)
	m.set_shader_parameter("atlas", _ground_paint.atlas_texture())
	m.set_shader_parameter("atlas_px", Vector2(_ground_paint.atlas_size))
	m.set_shader_parameter("row_tex", _ground_paint.row_texels())
	_ground.mesh = _ground_paint.mesh


## The road polylines (world px) the towns' tracks join.
static func road_lines() -> Array:
	_terrain_geometry()
	return _road_lines


## The land polygons with the table shader (behind this node's own drawing).
func _draw_table_land() -> void:
	if _table.material == null:
		var m := ShaderMaterial.new()
		m.shader = TABLE_LAND_SHADER
		m.set_shader_parameter("ground", Landscape.ground_tex)
		m.set_shader_parameter("elev", _elevation_tex())
		m.set_shader_parameter("coast", (_water.material as ShaderMaterial).get_shader_parameter("coast"))
		m.set_shader_parameter("field_px", Vector2(GeoFields.fine_width(), GeoFields.fine_height()) * GeoFields.sample_px())
		m.set_shader_parameter("elev_texel", Vector2(1.0 / GeoFields.fine_width(), 1.0 / GeoFields.fine_height()))
		m.set_shader_parameter("sample_m", GeoFields.sample_m())
		m.set_shader_parameter("ground_px", Vector2(CGrid.width(), CGrid.height()) * float(CGrid.cell_px()))
		_apply_town_shade(m)
		MapLook.apply(m)
		_table.material = m
		_sync_ground()
	var lsz := Vector2(CGrid.width(), CGrid.height()) * float(CGrid.cell_px())
	for mesh in land_meshes(lsz):
		_table.draw_mesh(mesh, null)


## The real elevation (metres) as a half-float texture, once per pack.
static func _elevation_tex() -> ImageTexture:
	_sync_gen()
	if _elev_tex == null or _elev_gen != Geo.gen:
		var img := Image.create_from_data(GeoFields.fine_width(), GeoFields.fine_height(), false, Image.FORMAT_RF,
			GeoFields.fine().to_byte_array())
		img.convert(Image.FORMAT_RH)
		_elev_tex = ImageTexture.create_from_image(img)
		_elev_gen = Geo.gen
	return _elev_tex


## The wave clock (SeaWaves.t, also the shader's `wave_t`): the sea only moves on "high".
func _process(delta: float) -> void:
	if _ink_state != InkLines.state:
		_ink_state = InkLines.state   # the ink probe passed (or failed): the lines are drawn again, by the mesh
		_beach_band = -9999
		queue_redraw()
	if _stage == 1:
		_stage = 2
		_heavy_frame = Engine.get_process_frames()
		if _edges != null:
			_edges.queue_redraw()
	elif _stage == 2:
		_stage = 0
		_heavy_frame = Engine.get_process_frames()
		if _coast_node != null:
			_coast_node.queue_redraw()
		_refresh_beach()
	if _water != null and _water_hi():
		SeaWaves.t += delta
		(_water.material as ShaderMaterial).set_shader_parameter("wave_t", SeaWaves.t)


## Water quality (saved): high = waves, surf foam and currents, low = depth tint and contour lines.
## Graphics Low (game/quality.gd) forces the still sea; trees and speckles are
## skipped when zoomed out beyond LOW_TREE_ZOOM (the relief texture stays).
const LOW_TREE_ZOOM := 0.9
static func _water_hi() -> bool:
	return water_high and not Quality.is_low()


static func set_water_high(on: bool, save := true) -> void:
	water_high = on
	if save:
		var cf := ConfigFile.new()
		cf.load(SETTINGS)
		cf.set_value("map", "water", "high" if on else "low")
		cf.save(SETTINGS)
	if instance != null and is_instance_valid(instance):
		var w: Node2D = instance.get("_water")
		if w != null:
			(w.material as ShaderMaterial).set_shader_parameter("hi", 1.0 if _water_hi() else 0.0)


static func load_view_pref() -> void:
	if _pref_loaded:
		return
	_pref_loaded = true
	var cf := ConfigFile.new()
	if cf.load(SETTINGS) == OK:
		terrain_view = int(cf.get_value("map", "terrain", 1)) != 0
		water_high = str(cf.get_value("map", "water", "high")) != "low"
		var sp := str(cf.get_value("map", "style", "auto"))
		style_pref = sp if sp == "table" or sp == "relief" else "auto"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map-view="):
			terrain_view = a.substr(11) != "political"
		elif a.begins_with("--map-water="):
			water_high = a.substr(12) != "low"
		elif a.begins_with("--map-style="):
			var sv: String = a.substr(12)
			style_pref = sv if sv == "table" or sv == "relief" else "auto"


## Switch the view (saved) and redraw the map.
## True when the map-table style is in force ("auto" is the table style for every pack: Rome opened in relief
## until 2026-11-26).
static func table_on() -> bool:
	load_view_pref()
	return style_pref != "relief"


## True when the sea lanes are drawn as rhumb lines (the table style's Terrain view).
static func rhumb_on() -> bool:
	return table_on() and terrain_view


## The dash and gap (before the line scale) of the pale sea lanes in the current style and view.
static func lane_dash(tbl: bool) -> float:
	return RHUMB_DASH if rhumb_on() else (LANE_TABLE_DASH if tbl else LANE_DASH)


static func lane_gap(tbl: bool) -> float:
	return RHUMB_GAP if rhumb_on() else (LANE_TABLE_GAP if tbl else LANE_GAP)


static func set_style(v: String, save := true) -> void:
	style_pref = v if v == "table" or v == "relief" else "auto"
	if save:
		var cf := ConfigFile.new()
		cf.load(SETTINGS)
		cf.set_value("map", "style", style_pref)
		cf.save(SETTINGS)
	if instance != null and is_instance_valid(instance):
		instance.call("_sync_style")


static func set_terrain_view(on: bool, save := true) -> void:
	terrain_view = on
	if save:
		var cf := ConfigFile.new()
		cf.load(SETTINGS)
		cf.set_value("map", "terrain", 1 if on else 0)
		cf.save(SETTINGS)
	if instance != null and is_instance_valid(instance):
		instance.queue_redraw()
		var w: Node2D = instance.get("_water")
		if w != null:
			(w.material as ShaderMaterial).set_shader_parameter("chart", 1.0 if on else 0.0)


## Zoomed-out level of detail (2026-10-27): below LOD_ZOOM (where the minis stop drawing) the map reads at a glance:
## ordinary settlements are small dots, capitals keep star and name, the owner washes are stronger, the sea lanes
## thinner. A few percent of hysteresis so nothing flickers at the threshold. `far_lod` is shared (the overlay reads it).
const LOD_ZOOM := 0.55
const LOD_HYST := 0.04
const LOD_WASH := 1.6        # factor on the owner wash alpha when far
const LOD_WASH_CAP := 0.5
const LOD_LANE := 0.7        # factor on the sea lanes' width when far
static var far_lod := false


## Called every frame with the zoom; redraws what depends on the level when it flips.
func update_lod(z: float) -> void:
	var f := far_lod
	if far_lod and z >= LOD_ZOOM * (1.0 + LOD_HYST):
		f = false
	elif not far_lod and z < LOD_ZOOM * (1.0 - LOD_HYST):
		f = true
	if f == far_lod:
		return
	far_lod = f
	queue_redraw()
	if _coast_node != null:
		_coast_node.queue_redraw()


## One mesh of the triangles of outlines (each triangulated here, once): drawn with draw_mesh it costs no triangulation at
## the draw. null when there is nothing to draw. The colour is the draw call's modulate (the mesh is white).
static func fill_mesh(loops: Array) -> ArrayMesh:
	var v := PackedVector2Array()
	var ix := PackedInt32Array()
	for lp in loops:
		var pts: PackedVector2Array = lp
		var tri := Geometry2D.triangulate_polygon(pts)
		if tri.is_empty():
			continue
		var base := v.size()
		v.append_array(pts)
		for i in tri:
			ix.append(base + i)
	if ix.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func set_reach(rt: PackedInt32Array, uni: PackedInt32Array = PackedInt32Array()) -> void:
	if rt == _reach_rt and uni == _union_rt and (not rt.is_empty() or reach_loops.is_empty()):
		return   # (the same reach: its outlines and fill are kept)
	_reach_rt = rt
	_union_rt = uni
	union_fill = []
	union_loops = []
	_union_mesh = null
	_reach_mesh = null
	if uni.size() == CGrid.count():
		# a set of armies: the cells ANY of them reaches this turn, drawn faint under the cells ALL reach (rt)
		union_loops = outline(mask_turns(uni, 1))
		for lp in union_loops:
			if _area(lp) > 0.0 and not Geometry2D.triangulate_polygon(lp).is_empty():
				union_fill.append(lp)
		_union_mesh = fill_mesh(union_fill)
	reach_rects = []
	reach_loops = []
	next_loops = []
	reach_fill = []
	_next_dashes = []
	_next_dashes_lw = -1.0
	if rt.size() != CGrid.count():
		_redraw_reach()
		return
	var px := float(CGrid.cell_px())
	var now := mask_turns(rt, 1)
	var two := mask_turns(rt, -1)
	reach_loops = outline(now)
	next_loops = outline(two)
	reach_fill = []
	var ok := true
	for lp in reach_loops:
		if _area(lp) > 0.0:
			if Geometry2D.triangulate_polygon(lp).is_empty():
				ok = false
			else:
				reach_fill.append(lp)
	_reach_mesh = fill_mesh(reach_fill)
	if not ok:
		var c := now.find(1)   # (a fill the smooth shapes cannot give: the cells' own squares)
		while c >= 0:
			reach_rects.append(Rect2(CGrid.cx(c) * px, CGrid.cy(c) * px, px, px))
			c = now.find(1, c + 1)
	_redraw_reach()


## Only the reach node is drawn again (before the first draw of the map: the whole map).
func _redraw_reach() -> void:
	if _reach_node != null:
		_reach_node.queue_redraw()
	else:
		queue_redraw()


## The selected region (outline and tint) changed: only its two nodes are drawn again.
func set_selected_region(r: int) -> void:
	if r == selected_region:
		return
	selected_region = r
	if _sel_node != null:
		_sel_node.queue_redraw()
	if _pulse_node != null:
		_pulse_node.queue_redraw()


## The state changed (a new preview, a resolved turn): the map is drawn again only when an owner changed, the
## only thing of the state it shows (the rest is the overlay's). The first call always draws.
func refresh_state() -> void:
	var own := PackedInt32Array()
	if not state.is_empty():
		own.resize(CData.region_count())
		for r in own.size():
			own[r] = -2 if FogView.never(r) else FogView.shown_owner(state, r)   # (fog: the owner as last seen)
	if own != _owners_drawn or own.is_empty():
		queue_redraw()


## Outlines of a set of cells (1 in `on`): the boundary edges chained into
## loops (map pixels), corners cut twice (Chaikin) so they read smooth.
static func outline(on: PackedByteArray) -> Array:
	var t_edges := ZProf.begin()
	var w := CGrid.width()
	var h := CGrid.height()
	var px := float(CGrid.cell_px())
	var vw := w + 1
	# (2026-11-26, packed arrays: a vertex has at most two edges leaving it. Edges leaving a vertex are kept in
	# the order they were added; the last added is taken first, as the Array of ends it replaced did.)
	var out0 := PackedInt32Array()
	var out1 := PackedInt32Array()
	out0.resize(vw * (h + 1))
	out1.resize(vw * (h + 1))   # (0 = none, else the end vertex + 1)
	var starts := PackedInt32Array()
	# Row by row in runs of cells (the arrays' own searches find them), so the work follows the outline's edges and
	# not the area: a run's ends are its vertical edges, the cells of a run the row above (below) does not have
	# are its top (bottom) edges. Of the two edges that can leave one vertex, the slot is fixed by the kind of edge
	# (bottom and left edges first, top and right edges last: what the cells' order gave), so the loops come out
	# as they did when every cell was looked at.
	var prev := PackedInt32Array()   # (the runs of the row above: x0, x1 pairs)
	var y := 0
	while y <= h:
		var cur := PackedInt32Array()
		var rs := y * w
		var re := rs + w
		var s := on.find(1, rs) if y < h else -1
		if s >= re or s < 0:
			if prev.is_empty():
				if s < 0 or y >= h:
					break
				y = s / w   # (nothing here or above: on to the next row with cells)
				continue
		else:
			while s >= 0 and s < re:
				var e := on.find(0, s)
				if e < 0 or e > re:
					e = re
				cur.append(s - rs)
				cur.append(e - rs)
				if e >= re:
					break
				s = on.find(1, e)
		var vy := y * vw
		for i in range(0, cur.size(), 2):
			_edge(out0, starts, vy + vw + cur[i], vy + cur[i], 0)             # left
			_edge(out1, starts, vy + cur[i + 1], vy + vw + cur[i + 1], 1)     # right
		for x in _runs_minus(cur, prev):
			_edge(out1, starts, vy + x, vy + x + 1, 1)                        # top
		for x in _runs_minus(prev, cur):
			_edge(out0, starts, vy + x + 1, vy + x, 0)                        # bottom of the row above
		prev = cur
		y += 1
	ZProf.add("p_ol_edges", t_edges)
	var t_chain := ZProf.begin()
	var loops: Array = []
	starts.sort()
	for s0 in starts:
		while out0[s0] != 0 or out1[s0] != 0:
			var pts := PackedVector2Array()
			var v: int = s0
			for guard in 100000:
				pts.append(Vector2((v % vw) * px, (v / vw) * px))
				var nv := 0
				if out1[v] != 0:
					nv = out1[v]
					out1[v] = 0
				elif out0[v] != 0:
					nv = out0[v]
					out0[v] = 0
				else:
					break
				v = nv - 1
				if v == s0:
					break
			if pts.size() >= 3:
				# Edge midpoints turn the cells' staircases into diagonals;
				# then two rounds of corner cutting.
				var mids := PackedVector2Array()
				var np := pts.size()
				mids.resize(np)
				for i in np:
					mids[i] = (pts[i] + pts[(i + 1) % np]) * 0.5
				var q := _smooth(_presmooth(mids))
				# (finer cells make twice the points a 20 px cell's outline had, and every consumer (the fill's
				# triangulation, the lines' tessellation, the labels) pays for each: the second round keeps the
				# points at three quarters of each segment only, back to the old spacing, within a quarter px of the line)
				loops.append(_smooth_late(q) if CGrid.s() >= 2 else _smooth(q))
	ZProf.add("p_ol_chain_smooth", t_chain)
	return loops


## (2026-11-26, 10 px cells) The rounding of an outline keeps its radius in map px, not in cells: Chaikin's corner
## cutting reaches about three segments, so on cells a half as long the same softness needs a wider reach first. A
## closed polygon is averaged with its neighbours (weights 1 2 1: the spread of half a segment squared; weights 1 1:
## a quarter) until the spread added equals what a 20 px cell's segments had on their own: 0.25 (s^2 - 1) segments
## squared (0 at 20 px, 0.75 at 10 px: one 1 2 1 pass and one 1 1 pass). The 10 px outline stays the finer truth.
static func _presmooth(pts: PackedVector2Array) -> PackedVector2Array:
	var need := 0.25 * float(CGrid.s() * CGrid.s() - 1)
	while need >= 0.5 - 0.001:
		pts = _avg(pts, false)
		need -= 0.5
	if need >= 0.25 - 0.001:
		pts = _avg(pts, true)
	return pts


static func _avg(pts: PackedVector2Array, pair: bool) -> PackedVector2Array:
	var n := pts.size()
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		if pair:
			out[i] = (pts[i] + pts[(i + 1) % n]) * 0.5
		else:
			out[i] = (pts[(i + n - 1) % n] + pts[i] * 2.0 + pts[(i + 1) % n]) * 0.25
	return out


static func _edge(slot: PackedInt32Array, starts: PackedInt32Array, a: int, b: int, _k: int) -> void:
	slot[a] = b + 1
	starts.append(a)


## The cells of the runs a (x0, x1 pairs) that no run of b covers.
static func _runs_minus(a: PackedInt32Array, b: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var nb := b.size()
	var j := 0
	for i in range(0, a.size(), 2):
		var x := a[i]
		var x1 := a[i + 1]
		while j < nb and b[j + 1] <= x:
			j += 2
		var k := j
		while x < x1:
			if k >= nb or b[k] >= x1:
				for xx in range(x, x1):
					out.append(xx)
				break
			for xx in range(x, b[k]):
				out.append(xx)
			x = maxi(x, b[k + 1])
			k += 2
	return out


## The cells of rt (a reach: turns, -1 not) reached within n turns (rt 0 .. n - 1), n < 0 any turn: a byte per cell.
## Found with the array's own searches, so the cost follows the cells reached, not the grid.
static func mask_turns(rt: PackedInt32Array, n: int = 1) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(rt.size())
	var want := rt.size() - rt.count(-1) if n < 0 else -1
	var found := 0
	var v := 0
	while v < 1000 and ((n < 0 and found < want) or (n >= 0 and v < n)):
		var c := rt.find(v)
		while c >= 0:
			m[c] = 1
			found += 1
			c = rt.find(v, c + 1)
		v += 1
	return m


## Shoelace sum (positive: an outer outline, negative: a hole).
static func _area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		a += pts[i].cross(pts[(i + 1) % pts.size()])
	return a


## One Chaikin pass over a closed polygon.
static func _smooth(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		out.append(a.lerp(b, 0.25))
		out.append(a.lerp(b, 0.75))
	return out


## The points of a Chaikin pass that lie three quarters along each segment (half the points of `_smooth`).
static func _smooth_late(pts: PackedVector2Array) -> PackedVector2Array:
	var n := pts.size()
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		out[i] = pts[i].lerp(pts[(i + 1) % n], 0.75)
	return out


## Land colour of region r owned by o: its ground palette, then the owner.
static func region_color(r: int, o: int) -> Color:
	var g := GroundPalette.land_color(int(CData.REGIONS[r]["ground"])).lightened(GROUND_LIFT)
	if o < 0:
		return g.lerp(Color(0.55, 0.55, 0.52), 0.25)
	return g.lerp(CData.faction_color(o), TINT)


## A polygon as a mesh (triangulated once, with uv = point / sz), or null.
static func _poly_mesh(poly: PackedVector2Array, sz: Vector2) -> ArrayMesh:
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		return null
	var uv := PackedVector2Array()
	uv.resize(poly.size())
	for i in poly.size():
		uv[i] = poly[i] / sz
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = poly
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## The land and island polygons as meshes, uv over the grid's size sz.
static func land_meshes(sz: Vector2) -> Array:
	_sync_gen()
	if _land_meshes.is_empty() or _land_sz != sz:
		_land_meshes = []
		_land_sz = sz
		for poly in Geo.lands() + Geo.islands():
			var m := _poly_mesh(poly, sz)
			if m != null:
				_land_meshes.append(m)
				continue
			if CData.pack != "west":
				continue   # (Rome's one tiny failing islet stays as it was: that look is frozen)
			# A coastline that crosses itself does not triangulate (the West
			# mainland): clean it first and mesh each outer piece (lakes stay land).
			for part in Geometry2D.merge_polygons(poly, PackedVector2Array()):
				if Geometry2D.is_polygon_clockwise(part):
					continue
				var pm := _poly_mesh(part, sz)
				if pm != null:
					_land_meshes.append(pm)
	return _land_meshes


## Fill region r's territory with col (cached meshes: the territory polygons
## follow the fine coast and are too big to triangulate at every redraw).
func _fill_cell(r: int, col: Color) -> void:
	for m in cell_meshes(r):
		draw_mesh(m, null, Transform2D.IDENTITY, col)


const INDEP_EDGE := Color(0.62, 0.62, 0.58, 0.95)
static var _indep_cache := {}
static var _indep_gen := -1


## Dash segments (point pairs, world units) along the outline of region r.
static func _indep_dashes(r: int) -> Array:
	_sync_gen()
	if _indep_gen != Geo.gen:
		_indep_cache = {}
		_indep_gen = Geo.gen
	if _indep_cache.has(r):
		return _indep_cache[r]
	var out: Array = []
	for piece in Geo.smooth_cell(r):
		var segs := PackedVector2Array()
		var on := true
		var left := 9.0
		var n: int = piece.size()
		for i in n:
			var a: Vector2 = piece[i]
			var b: Vector2 = piece[(i + 1) % n]
			var seg_len := a.distance_to(b)
			var t := 0.0
			while t < seg_len:
				var step := minf(left, seg_len - t)
				if on:
					segs.append(a.lerp(b, t / seg_len))
					segs.append(a.lerp(b, (t + step) / seg_len))
				t += step
				left -= step
				if left <= 0.0001:
					on = not on
					left = 9.0 if on else 6.0
		out.append(segs)
	_indep_cache[r] = out
	return out


static func cell_meshes(r: int) -> Array:
	_sync_gen()
	if not _cell_meshes.has(r):
		var ms: Array = []
		var raw: Array = Geo.cell(r)
		var sm: Array = Geo.smooth_cell(r)
		for k in sm.size():
			var m := _poly_mesh(sm[k], Vector2.ONE)
			if m == null:
				m = _poly_mesh(raw[k], Vector2.ONE)   # (a smoothed ring that does not triangulate: the plain one)
			if m != null:
				ms.append(m)
		_cell_meshes[r] = ms
	return _cell_meshes[r]


static var last_draw_ms := 0.0   # the last _draw's cost (ms), for the frame benches


func _draw() -> void:
	var t_draw := Time.get_ticks_usec()
	_draw_all()
	ZProf.add("map_view_draw", t_draw)
	last_draw_ms = float(Time.get_ticks_usec() - t_draw) / 1000.0


func _draw_all() -> void:
	var lw := 1.0 / maxf(zoom, 0.05)
	var land_view := terrain_view and grid and not state.is_empty()
	if _water != null:
		(_water.material as ShaderMaterial).set_shader_parameter("chart", 1.0 if terrain_view else 0.0)
	if land_view:
		_terrain_geometry()
	var tbl := land_view and table_on()
	if _table != null:
		if _ground != null:
			_ground.visible = tbl
		if _table.visible != tbl:
			_table.visible = tbl
			if tbl:
				_table.queue_redraw()
	# (The sea is the water node behind this one.)
	var lsz := Vector2(CGrid.width(), CGrid.height()) * float(CGrid.cell_px())
	var lmeshes := land_meshes(lsz)
	if not tbl:
		for m in lmeshes:
			draw_mesh(m, null, Transform2D.IDENTITY, LAND)
	if state.is_empty():
		return
	# Territories.
	# Each region's land is its ground palette (the colour of its battle
	# maps: arid, dry, green, rocky), tinted by its owner.
	if land_view:
		# Terrain view: the ground texture over the land, the owner a
		# translucent tint over it.
		if not tbl:
			for m in lmeshes:
				draw_mesh(m, Landscape.ground_tex)
		for r in CData.region_count():
			var o := FogView.shown_owner(state, r)
			if o >= 0:
				var tc := CData.faction_color(o)
				tc.a = TABLE_TINT if tbl else TERRAIN_TINT
				if far_lod:
					tc.a = minf(tc.a * LOD_WASH, LOD_WASH_CAP)
				_fill_cell(r, tc)
		# Rivers: a faint green and a pale bank under the blue line.
		for ln in _river_lines:
			draw_polyline(ln, COL_BANK_GREEN, BANK_GREEN_W * lw, true)
			draw_polyline(ln, Landscape.COL_BANK, (RIVER_W + BANK_W) * lw, true)
	else:
		for r in CData.region_count():
			var o := FogView.shown_owner(state, r)
			var col := region_color(r, o)
			_fill_cell(r, col)
	if grid:
		_terrain_geometry()
		var rtex: Texture2D = Landscape.relief_tex if land_view else _shade_tex
		if rtex != null and not tbl:
			for m in lmeshes:
				draw_mesh(m, rtex)
		if land_view:
			if zoom >= LOW_TREE_ZOOM or not Quality.is_low():
				draw_mesh(Landscape.mesh, null)
		else:
			draw_hills(self, _hill_segs[0], 0, lw)
			draw_hills(self, _hill_segs[1], 1, lw)
	# (the reach is the first child, the selected region's outline a child after the edges: both drawn with the map)
	_owners_drawn = PackedInt32Array()
	if not state.is_empty():
		_owners_drawn.resize(CData.region_count())
		for r in _owners_drawn.size():
			_owners_drawn[r] = -2 if FogView.never(r) else FogView.shown_owner(state, r)
	if _reach_node != null:
		_reach_node.queue_redraw()
	if _sel_node != null:
		_sel_node.queue_redraw()
	# (the owner edges, borders and target outlines, then the coast, roads and rivers are children drawn after this one:
	# their redraws are staged over the next frames, see _process)
	_tbl = tbl
	_stage = 1
	if _pulse_node != null:
		_pulse_node.queue_redraw()


## The destinations of the selected army, blocked cells and the selected region: tints that pulse, so a child node
## redrawn every frame while there are any (the rest of the map is not).
func _draw_pulse() -> void:
	var a := 0.25 + 0.15 * sin(pulse * 4.0)
	for r in targets:
		var tt := int(target_turns.get(r, 0))
		if tt >= 2:
			continue
		var hc := target_fill(attack_targets.has(r), tt, a)
		for m in cell_meshes(r):
			_pulse_node.draw_mesh(m, null, Transform2D.IDENTITY, hc)
	for r in blocked_targets:
		for m in cell_meshes(r):
			_pulse_node.draw_mesh(m, null, Transform2D.IDENTITY, COL_BLOCKED)
	if selected_region >= 0:
		for m in cell_meshes(selected_region):
			_pulse_node.draw_mesh(m, null, Transform2D.IDENTITY, Color(1, 1, 0.8, 0.22))


## True while the staged redraw of the edges and coast is still to come (the screen then lets the overlay slide).
func heavy_pending() -> bool:
	return _stage != 0 or _heavy_frame == Engine.get_process_frames()


## Redraw only the pulsing tints (the screen calls it every frame while a destination is shown).
func redraw_pulse() -> void:
	if _pulse_node != null:
		_pulse_node.queue_redraw()


## The territory edges and outlines (child node `_edges`): the owner's band, the borders, the targets' outlines.
func _draw_edges() -> void:
	if (state.get("regions", []) as Array).size() != CData.region_count():
		return   # (no campaign loaded, or the state of another pack: nothing to outline)
	var t0 := ZProf.begin()
	var lw := 1.0 / maxf(zoom, 0.05)
	var tbl := _tbl
	# The owner bands, the independent dashes and the borders: one ink mesh (ink_lines.gd), rebuilt only when a
	# region turns seen / independent / owned or the style changes; an owner change only recolours it.
	var ink := _edges_ink(tbl)
	ink.draw(_edges, lw)
	# (the targets' outlines are drawn as before, after the mesh: they pass through the ink shader unchanged)
	for r in targets:
		var te := target_edge(attack_targets.has(r), int(target_turns.get(r, 0)))
		for piece in Geo.smooth_cell(r):
			var closed: PackedVector2Array = piece.duplicate()
			closed.append(piece[0])
			_edges.draw_polyline(closed, te[0], float(te[1]) * lw, true)
	for r in blocked_targets:
		for piece in Geo.smooth_cell(r):
			var closed: PackedVector2Array = piece.duplicate()
			closed.append(piece[0])
			_edges.draw_polyline(closed, COL_BLOCKED_EDGE, 2.0 * lw, true)
		# A small cross on the settlement: "not this turn".
		draw_blocked_cross(_edges, Geo.site(r), lw)
	ZProf.add("mv_edges", t0)


## The edges' ink: in drawing order, per region an owner band (a band of the owner's colour inside each territory,
## so the owner reads at once whatever the ground; in the table style over a dark border) or, independent land in
## the table style, a neutral grey dashed border (no wash); then one thin border line round every region (darker
## where owners differ is implied by the tint; one thin line everywhere keeps it light). No border round land
## never seen (fog).
func _edges_ink(tbl: bool) -> InkLines:
	var n := CData.region_count()
	var cls := PackedByteArray()
	cls.resize(n)
	var owners := PackedInt32Array()
	owners.resize(n)
	for r in n:
		if FogView.never(r):
			continue
		owners[r] = FogView.shown_owner(state, r)
		cls[r] = 1 if owners[r] < 0 else 2
	var key := "%d:%d:%s" % [_gen, 1 if tbl else 0, cls.hex_encode()]
	if key != _edges_key or _edges_batch == null:
		_edges_key = key
		_edges_batch = InkLines.new()
		_edges_band = {}
		var b := _edges_batch
		for r in n:
			if cls[r] == 0:
				continue
			if cls[r] == 1:
				if tbl:
					for dsh in _indep_dashes(r):
						b.multiline(dsh, Color(0.12, 0.08, 0.05, 0.5), TABLE_EDGE_W + 1.0)
						b.multiline(dsh, INDEP_EDGE, TABLE_EDGE_W * 0.8)
				continue
			var ids := PackedInt32Array()
			for piece in Geo.smooth_cell(r):
				var closed: PackedVector2Array = piece.duplicate()
				closed.append(piece[0])
				if tbl:
					b.polyline(closed, TABLE_BORDER, TABLE_EDGE_W + 1.6)
				ids.append(b.polyline(closed, Color.WHITE, TABLE_EDGE_W if tbl else OWNER_EDGE_W))
			_edges_band[r] = ids
		for r in n:
			if cls[r] == 0:
				continue
			for piece in Geo.smooth_cell(r):
				var closed: PackedVector2Array = piece.duplicate()
				closed.append(piece[0])
				b.polyline(closed, Color(0.1, 0.1, 0.08, 0.7 if tbl else 0.45), 1.8 if tbl else 1.2)
		b.commit()
	for r in _edges_band:
		var ec := CData.faction_color(owners[r])
		ec.a = OWNER_EDGE_A
		for id in _edges_band[r]:
			_edges_batch.set_color(id, ec)
	return _edges_batch


## The selected region's outline (its own node over the edges: selecting a region does not redraw them).
func _draw_sel() -> void:
	if selected_region < 0 or state.is_empty():
		return
	var lw := 1.0 / maxf(zoom, 0.05)
	for piece in Geo.smooth_cell(selected_region):
		var closed: PackedVector2Array = piece.duplicate()
		closed.append(piece[0])
		_sel_node.draw_polyline(closed, Color(1, 1, 0.75, 1.0), 3.0 * lw, true)


func _draw_reach_node() -> void:
	if grid and not state.is_empty():
		_draw_reach(_reach_node, 1.0 / maxf(zoom, 0.05))


## The coastline, roads, rivers, crossings and sea lanes (child node `_coast_node`).
func _draw_lane_node() -> void:
	if grid:
		_draw_lanes_ink(1.0 / maxf(zoom, 0.05))


func _draw_coast() -> void:
	var t0 := ZProf.begin()
	_lane_node.queue_redraw()
	_draw_coast_body()
	ZProf.add("mv_coast", t0)


func _draw_coast_body() -> void:
	var lw := 1.0 / maxf(zoom, 0.05)
	# Coastline, then (grid) the roads and rivers: one ink mesh (ink_lines.gd) per pack and style.
	var tbl := table_on()
	var key := "%d:%d:%d" % [_gen, 1 if tbl else 0, 1 if grid else 0]
	if key != _coast_key or _coast_batch == null:
		_coast_key = key
		_coast_batch = InkLines.new()
		var b := _coast_batch
		for poly in Geo.lands() + Geo.islands():
			var closed: PackedVector2Array = poly.duplicate()
			closed.append(poly[0])
			b.polyline(closed, COAST, 1.6)
		if grid:
			if tbl:
				var c := COL_TRACK
				for ln in _track_lines:
					b.polyline(ln, Color(c.r * 0.38, c.g * 0.34, c.b * 0.3, 0.62), TRACK_CORE_W + 1.6)
					b.polyline(ln, Color(c.lightened(0.38), 0.9), TRACK_CORE_W - 0.5)
			else:
				for ln in _road_lines:
					b.polyline(ln, Color(0.16, 0.10, 0.04, 0.6), ROAD_W + 1.5)
					b.polyline(ln, COL_ROAD, ROAD_W)
			for ln in _river_lines:
				b.polyline(ln, COL_RIVER, RIVER_W)
		b.commit()
	_coast_batch.draw(_coast_node, lw)
	# (what follows passes through the ink shader unchanged)
	# Land routes (dashed) and sea lanes (dotted, light blue).
	if grid:
		# The crossings over the rivers.
		for cm in _cross_marks:
			if int(cm[2]) == 0:
				draw_ford(_coast_node, cm[0], cm[1], lw)
			else:
				draw_bridge(_coast_node, cm[0], cm[1], lw)
		# The ferry lanes (Rome's two corridors over painted water: ferries.gd, ferry_layer.gd draws the stages and boats).
		for fi in Ferries.list().size():
			draw_ferry_lane(_coast_node, (Ferries.list()[fi]["poly"] as PackedVector2Array), lw, tbl)
		# Sea lanes (every pack, both styles): curves through the sea between the ports. They are trade routes
		# in a pack with ships, where armies cross on fleets, and the armies' links in one without. (Drawn by the
		# child `_lane_node`, right after this node: _draw_lanes_ink.)
		return
	for pair in CData.ROUTES:
		var p0 := Geo.site(CData.region_index(pair[0]))
		var p1 := Geo.site(CData.region_index(pair[1]))
		draw_route(_coast_node, p0, p1, lw)
	for pair in CData.SEA_LANES:
		var p0 := Geo.site(CData.region_index(pair[0]))
		var p1 := Geo.site(CData.region_index(pair[1]))
		draw_sea_lane(_coast_node, p0, p1, lw)


## The sea lanes as dashed curves (dashes cut for this line scale and style, cached), as one ink mesh
## (ink_lines.gd) on the coast node's child `_lane_node` (drawn right after the coast node: the same order).
func _draw_lanes_ink(lw: float) -> void:
	var tbl := table_on()
	var rh := rhumb_on()
	var wk := LOD_LANE if far_lod else 1.0   # (zoomed out the lanes are thinner, the dashes the same)
	var key := "%d:%.4f:%s" % [_gen, lw, "h" if rh else ("t" if tbl else "r")]
	if key != _lane_dash_key:
		_lane_dash_key = key
		_lane_dashes = []
		for ln in _lane_lines:
			_lane_dashes.append(dash_polyline(ln, lane_dash(tbl) * lw, lane_gap(tbl) * lw))
	var ikey := "%s:%.3f" % [key, wk]
	if ikey != _lane_ink_key or _lane_batch == null:
		_lane_ink_key = ikey
		_lane_batch = InkLines.new()
		var b := _lane_batch
		for segs in _lane_dashes:
			if (segs as PackedVector2Array).size() >= 2:
				if rh:
					b.multiline(segs, COL_RHUMB, RHUMB_W * wk)
				elif tbl:
					b.multiline(segs, Color(0.05, 0.12, 0.2, 0.10), (LANE_TABLE_W + 1.6) * wk)
					b.multiline(segs, COL_LANE_TABLE, LANE_TABLE_W * wk)
				else:
					b.multiline(segs, COL_SEA_LANE, LANE_W * wk)
		b.commit()
	_lane_batch.draw(_lane_node, lw)


# ----------------------------------------------------------- beaches and cliffs ---

## True when cell c (land or sea) is open sea: where fleets sail (CFleet.is_sea; a pack without ships: any sea).
static func _open_sea(c: int) -> bool:
	if CData.ships_on():
		return CFleet.is_sea(c)
	return CGrid.region(c) == -1


## What kind of coast land cell c is: 1 a landing coast (a passable cell with open sea in one of its 8 neighbours:
## where CFleet.land_ok can hold, the geometric part of the rule), 2 other coast (water beside it no fleet sails, or
## unclaimed land), 0 not coast.
static func coast_class(c: int) -> int:
	if c < 0 or CGrid.region(c) == -1:
		return 0
	if _coast_class.size() != CGrid.count():
		_coast_class.resize(CGrid.count())
		_coast_class.fill(255)
	if _coast_class[c] != 255:
		return _coast_class[c]
	var k := 0
	for d in 8:
		var j := CGrid.at(CGrid.cx(c) + CGrid.DX[d], CGrid.cy(c) + CGrid.DY[d])
		if j < 0 or CGrid.region(j) != -1:
			continue
		if _open_sea(j) and CGrid.passable(c):
			k = 1
			break
		k = 2
	_coast_class[c] = k
	return k


## The land cell a coastline sample belongs to: the first land cell inland of it, and its coast class (cell, class).
static func _sample_cell(p: Vector2, n: Vector2) -> Array:
	var px := float(CGrid.cell_px())
	var best := -1
	var cls := 0
	for dist in [3.0, 9.0]:
		var q: Vector2 = p + n * dist
		var c := CGrid.at(int(floor(q.x / px)), int(floor(q.y / px)))
		if c < 0 or CGrid.region(c) == -1:
			continue
		var k := coast_class(c)
		if k > 0:
			return [c, k]
		if best < 0:
			best = c
	if best < 0:
		return [-1, 0]
	# (the polygon and the raster differ by a fraction of a cell: take a coast cell beside it)
	for d in 8:
		var j := CGrid.at(CGrid.cx(best) + CGrid.DX[d], CGrid.cy(best) + CGrid.DY[d])
		var k2 := coast_class(j)
		if k2 == 1:
			return [j, 1]
		if k2 == 2:
			cls = 2
			best = j
	return [best, cls] if cls > 0 else [-1, 0]


## Samples every land polygon's outline every BEACH_STEP and groups the runs of one kind (once, with the geometry).
static func _build_coast_dressing() -> void:
	var t0 := Time.get_ticks_usec()
	_coast_runs = []
	_coast_class = PackedByteArray()
	_coast_drawn = PackedByteArray()
	_coast_drawn.resize(CGrid.count())
	_coast_unseen = PackedInt32Array()
	_beach_cell_pts = {}
	for poly in Geo.lands() + Geo.islands():
		var pl: PackedVector2Array = poly
		var m := pl.size()
		if m < 3:
			continue
		var cur_kind := 0
		var pts := PackedVector2Array()
		var nrm := PackedVector2Array()
		var carry := 0.0
		for i in m:
			var a := pl[i]
			var b := pl[(i + 1) % m]
			var seg := b - a
			var ln := seg.length()
			if ln < 0.001:
				continue
			var t := seg / ln
			var n0 := Vector2(-t.y, t.x)
			var pos := carry
			while pos < ln:
				var p := a + t * pos
				# the land side: the normal or its opposite, whichever has land just inland
				var sc := _sample_cell(p, n0)
				var nn := n0
				if int(sc[0]) < 0:
					sc = _sample_cell(p, -n0)
					nn = -n0
				var kind: int = int(sc[1])
				if kind != cur_kind and not pts.is_empty():
					_coast_runs.append([cur_kind, pts, nrm])
					pts = PackedVector2Array()
					nrm = PackedVector2Array()
				cur_kind = kind
				if kind > 0:
					pts.append(p)
					nrm.append(nn)
					var c: int = int(sc[0])
					_coast_drawn[c] = _coast_drawn[c] | kind
					if kind == 1:
						var bp: PackedVector2Array = _beach_cell_pts.get(c, PackedVector2Array())
						bp.append(p)   # (a packed array is a value: put it back)
						_beach_cell_pts[c] = bp
				pos += BEACH_STEP
			carry = pos - ln
		if not pts.is_empty():
			_coast_runs.append([cur_kind, pts, nrm])
	# A coast cell the outline did not cross (a corner, a spit): the three coastline samples of the same kind nearest
	# its centre (any kind when none) are its strip, so the dressing stays on the coastline.
	var px := float(CGrid.cell_px())
	var w := CGrid.width()
	var buckets := {}   # cell -> Array of [run, index] of the samples inside it
	for ri in _coast_runs.size():
		var rp: PackedVector2Array = _coast_runs[ri][1]
		for i in rp.size():
			var bc := CGrid.at(int(floor(rp[i].x / px)), int(floor(rp[i].y / px)))
			if not buckets.has(bc):
				buckets[bc] = []
			(buckets[bc] as Array).append([ri, i])
	for c in CGrid.count():
		var k := coast_class(c)
		if k == 0 or (_coast_drawn[c] & k) != 0:
			continue
		var ctr := Vector2((c % w + 0.5) * px, (c / w + 0.5) * px)
		var best: Array = []
		var bd := INF
		for want_kind in [k, 0]:
			for dy in range(-CGrid.m(2), CGrid.m(2) + 1):   # (two old cells of map distance)
				for dx in range(-CGrid.m(2), CGrid.m(2) + 1):
					var bc2 := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c) + dy)
					for e in buckets.get(bc2, []):
						var run: Array = _coast_runs[int(e[0])]
						if want_kind != 0 and int(run[0]) != want_kind:
							continue
						var d := ctr.distance_squared_to((run[1] as PackedVector2Array)[int(e[1])])
						if d < bd:
							bd = d
							best = e
			if not best.is_empty():
				break
		if best.is_empty():
			# (no outline within two cells: cells the grid gives a region but the map draws as sea; nothing to dress)
			_coast_unseen.append(c)
			continue
		var src: Array = _coast_runs[int(best[0])]
		var sp: PackedVector2Array = src[1]
		var sn: PackedVector2Array = src[2]
		var fpts := PackedVector2Array()
		var fn := PackedVector2Array()
		for i in range(maxi(0, int(best[1]) - 1), mini(sp.size(), int(best[1]) + 2)):
			fpts.append(sp[i])
			fn.append(sn[i])
		_coast_runs.append([k, fpts, fn])
		_coast_drawn[c] = _coast_drawn[c] | k
		if k == 1:
			_beach_cell_pts[c] = fpts
	var cells: Array = _beach_cell_pts.keys()
	cells.sort()
	_beach_cells = PackedInt32Array(cells)
	_coast_ms = (Time.get_ticks_usec() - t0) / 1000.0


## Every cell with a beach, ascending (the cells a landing can aim for).
static func beach_cells() -> PackedInt32Array:
	return _beach_cells


## The coast points (map px) of cell c's beach, empty when it has none.
static func beach_points(c: int) -> PackedVector2Array:
	return _beach_cell_pts.get(c, PackedVector2Array())


## Counts for the tests: the cells with a drawn beach segment, with a cliff segment, and the runs.
static func coast_counts() -> Array:
	var nb := 0
	var nc := 0
	for v in _coast_drawn:
		if (v & 1) != 0:
			nb += 1
		if (v & 2) != 0:
			nc += 1
	return [nb, nc, _coast_runs.size(), _coast_ms]


## Coast cells the grid knows and the map does not draw as land (so they carry no dressing).
static func coast_unseen() -> PackedInt32Array:
	return _coast_unseen


## True when a segment of kind (1 beach, 2 cliff) was built for cell c.
static func coast_drawn(c: int, kind: int) -> bool:
	return c >= 0 and c < _coast_drawn.size() and (_coast_drawn[c] & kind) != 0


## The runs offset for this zoom band (the strip sits inland of the coastline by a fixed screen distance).
static func _coast_geometry(lw: float, tbl: bool) -> Array:
	var band := int(round(log(maxf(lw, 0.001)) / log(BEACH_BAND)))
	var key := "%d:%d:%s" % [_gen, band, "t" if tbl else "r"]
	if key == _coast_geo_key:
		return _coast_geo
	_coast_geo_key = key
	_coast_geo = []
	var lq := pow(BEACH_BAND, float(band))
	var stride := maxi(1, int(ceil(CLIFF_TICK_GAP * lq / BEACH_STEP)))
	for run in _coast_runs:
		var pts: PackedVector2Array = run[1]
		var nrm0: PackedVector2Array = run[2]
		var n := pts.size()
		var nrm := PackedVector2Array()   # (the normals averaged over their neighbours: no kinks at the polygon's corners)
		nrm.resize(n)
		for i in n:
			var sum := nrm0[i] * 2.0
			if i > 0:
				sum += nrm0[i - 1]
			if i < n - 1:
				sum += nrm0[i + 1]
			nrm[i] = sum.normalized() if sum.length() > 0.01 else nrm0[i]
		if int(run[0]) == 1:
			var line := PackedVector2Array()
			var foam := PackedVector2Array()
			line.resize(n)
			foam.resize(n)
			var off := (3.0 if tbl else 1.7) * lq
			for i in n:
				line[i] = pts[i] + nrm[i] * off
				foam[i] = pts[i] - nrm[i] * (1.2 * lq)
			_coast_geo.append([1, line, foam, PackedVector2Array()])
		else:
			var line2 := PackedVector2Array()
			line2.resize(n)
			var ticks := PackedVector2Array()
			for i in n:
				line2[i] = pts[i] + nrm[i] * (0.7 * lq)
				if tbl and i % stride == 0:
					ticks.append(pts[i] + nrm[i] * (0.7 * lq))
					ticks.append(pts[i] + nrm[i] * ((0.7 + CLIFF_TICK_LEN) * lq))
			_coast_geo.append([2, line2, PackedVector2Array(), ticks])
	return _coast_geo


## The zoom band of line scale lw (BEACH_BAND steps), with the style and the pack folded in.
static func _beach_band_of(lw: float) -> int:
	return int(round(log(maxf(lw, 0.001)) / log(BEACH_BAND))) * 4 + (1 if table_on() else 0) + _gen * 100000


## Draw the beach node again when the zoom band (or the style, the pack) changed since it was drawn.
func _refresh_beach() -> void:
	if _beach_node == null:
		return
	if not grid:
		return
	var band := _beach_band_of(1.0 / maxf(zoom, 0.05))
	if band != _beach_band:
		_beach_band = band
		_beach_node.queue_redraw()


func _draw_beach_node() -> void:
	if not grid:
		return
	var t0 := ZProf.begin()
	var lw := 1.0 / maxf(zoom, 0.05)
	var lq := pow(BEACH_BAND, float(int(round(log(maxf(lw, 0.001)) / log(BEACH_BAND)))))
	var ink := _beach_ink(lq)
	ink.draw(_beach_node, lq, lq)
	ZProf.add("mv_beach", t0)


## The beaches and cliffs as one ink mesh (ink_lines.gd): the strips are the coast runs moved along their normals
## by the zoom band's scale (the shader's `ls`), so one mesh serves every band; only the cliff ticks' spacing
## (a stride of samples) depends on the band, a mesh per stride (at most a handful). The same drawing as
## _draw_coast_dressing (draw_beach, draw_cliff).
func _beach_ink(lq: float) -> InkLines:
	var tbl := table_on()
	var stride := maxi(1, int(ceil(CLIFF_TICK_GAP * lq / BEACH_STEP))) if tbl else 0
	var key := "%d:%d:%d" % [_gen, 1 if tbl else 0, stride]
	if key == _beach_key and _beach_batch != null:
		return _beach_batch
	if _beach_cache_gen != _gen:
		_beach_cache = {}
		_beach_cache_gen = _gen
	_beach_key = key
	if _beach_cache.has(key):
		_beach_batch = _beach_cache[key]
		return _beach_batch
	var b := InkLines.new()
	for run in _coast_runs:
		var pts: PackedVector2Array = run[1]
		var nrm0: PackedVector2Array = run[2]
		var n := pts.size()
		if n < 2:
			continue
		var nrm := PackedVector2Array()   # (the normals averaged over their neighbours: no kinks at the polygon's corners)
		nrm.resize(n)
		for i in n:
			var sum := nrm0[i] * 2.0
			if i > 0:
				sum += nrm0[i - 1]
			if i < n - 1:
				sum += nrm0[i + 1]
			nrm[i] = sum.normalized() if sum.length() > 0.01 else nrm0[i]
		if int(run[0]) == 1:
			var off := Transform2D(0.0, Vector2(3.0 if tbl else 1.7, 3.0 if tbl else 1.7), 0.0, Vector2.ZERO) * nrm
			if tbl:
				var c := COL_SAND
				b.polyline(pts, Color(COL_FOAM.r, COL_FOAM.g, COL_FOAM.b, 0.5), 1.3,
					Transform2D(0.0, Vector2(-1.2, -1.2), 0.0, Vector2.ZERO) * nrm)
				b.polyline(pts, Color(c.r, c.g, c.b, 0.25), 7.0, off)
				b.polyline(pts, Color(c.r, c.g, c.b, 0.5), 5.6, off)
				b.polyline(pts, Color(c.r, c.g, c.b, 0.95), 4.0, off)
			else:
				b.polyline(pts, Color(COL_SAND.r, COL_SAND.g, COL_SAND.b, 0.95), 2.2, off)
		else:
			var off2 := Transform2D(0.0, Vector2(0.7, 0.7), 0.0, Vector2.ZERO) * nrm
			if tbl:
				b.polyline(pts, Color(COL_ROCK.r, COL_ROCK.g, COL_ROCK.b, 0.95), 2.6, off2)
				var tp := PackedVector2Array()
				var to := PackedVector2Array()
				for i in range(0, n, stride):
					tp.append(pts[i])
					tp.append(pts[i])
					to.append(nrm[i] * 0.7)
					to.append(nrm[i] * (0.7 + CLIFF_TICK_LEN))
				if tp.size() >= 2:
					b.multiline(tp, Color(COL_ROCK.r, COL_ROCK.g, COL_ROCK.b, 0.8), 1.1, to)
			else:
				b.polyline(pts, Color(COL_ROCK_RELIEF.r, COL_ROCK_RELIEF.g, COL_ROCK_RELIEF.b, 0.97), 2.8, off2)
	b.commit()
	_beach_cache[key] = b
	_beach_batch = b
	return b


## Beach and cliff strips along the coastline, in the table or the relief style, widths for the zoom band of lw.
static func _draw_coast_dressing(ci: CanvasItem, lw: float) -> void:
	var tbl := table_on()
	var lq := pow(BEACH_BAND, float(int(round(log(maxf(lw, 0.001)) / log(BEACH_BAND)))))
	for g in _coast_geometry(lw, tbl):
		var line: PackedVector2Array = g[1]
		if line.size() < 2:
			continue
		if int(g[0]) == 1:
			draw_beach(ci, line, g[2], lq, tbl)
		else:
			draw_cliff(ci, line, g[3], lq, tbl)


## A beach: a sand strip (pale ribbon with a soft edge and a faint foam line on the water side in the table style, a
## thin sand band on the relief).
static func draw_beach(ci: CanvasItem, line: PackedVector2Array, foam: PackedVector2Array, lw: float, tbl: bool) -> void:
	if tbl:
		var c := COL_SAND
		if foam.size() >= 2:
			ci.draw_polyline(foam, Color(COL_FOAM.r, COL_FOAM.g, COL_FOAM.b, 0.5), 1.3 * lw, true)
		ci.draw_polyline(line, Color(c.r, c.g, c.b, 0.25), 7.0 * lw, true)
		ci.draw_polyline(line, Color(c.r, c.g, c.b, 0.5), 5.6 * lw, true)
		ci.draw_polyline(line, Color(c.r, c.g, c.b, 0.95), 4.0 * lw, true)
	else:
		ci.draw_polyline(line, Color(COL_SAND.r, COL_SAND.g, COL_SAND.b, 0.95), 2.2 * lw, true)


## A cliff: a dark rock line, with short hatch ticks inland in the table style; a darker coast line on the relief.
static func draw_cliff(ci: CanvasItem, line: PackedVector2Array, ticks: PackedVector2Array, lw: float, tbl: bool) -> void:
	if tbl:
		ci.draw_polyline(line, Color(COL_ROCK.r, COL_ROCK.g, COL_ROCK.b, 0.95), 2.6 * lw, true)
		if ticks.size() >= 2:
			ci.draw_multiline(ticks, Color(COL_ROCK.r, COL_ROCK.g, COL_ROCK.b, 0.8), 1.1 * lw, true)
	else:
		ci.draw_polyline(line, Color(COL_ROCK_RELIEF.r, COL_ROCK_RELIEF.g, COL_ROCK_RELIEF.b, 0.97), 2.8 * lw, true)



## The steps of preparing the campaign map for the loading panel:
## [[label, Callable], ...] (each is cheap once done).
static func prepare_steps() -> Array:
	return [["Building the map", geometry_lines],
		["Shading the relief (first time only)" if not Landscape.relief_cached() else "Loading the relief", Landscape.bake_relief],
		["Painting the landscape", _bake_land]]


## The landscape's glyphs (the forest is cleared round the towns in the table style).
static func _bake_land() -> void:
	Landscape.clear_towns = table_on()
	Landscape.models = table_on() and not Quality.is_low()
	Landscape.bake_land()


## The roads, rivers and hills geometry from the grid (once).
static func _terrain_geometry() -> void:
	_sync_gen()
	if not _hill_segs.is_empty():
		return
	Landscape.clear_towns = table_on()
	Landscape.models = table_on() and not Quality.is_low()
	Landscape.bake()
	geometry_lines()


## The map's own geometry without the landscape bake: the territory and land
## meshes, hills, the shade, roads, rivers and crossings (once). The loading
## panel runs it as its own step.
static func geometry_lines() -> void:
	_sync_gen()
	if not _hill_segs.is_empty():
		return
	var gsz := Vector2(CGrid.width(), CGrid.height()) * float(CGrid.cell_px())
	land_meshes(gsz)
	for r in CData.region_count():
		cell_meshes(r)
	var px := float(CGrid.cell_px())
	var hills := PackedVector2Array()
	var ridges := PackedVector2Array()  # (packed arrays are values: one variable each)
	# (2026-11-26: a hatch is one old cell's mark: drawn once for each old cell's block of cells, at the block's centre and
	# the old size; a ridge cell in the block makes it a ridge)
	var sk := CGrid.s()
	var opx := px * float(sk)
	var blocks := {}
	for c in CGrid.count():
		var ov := CGrid.terrain_override(c)
		if ov < 0:
			continue
		var bk := (CGrid.cy(c) / sk) * (CGrid.width() / sk + 1) + CGrid.cx(c) / sk
		blocks[bk] = maxi(int(blocks.get(bk, 0)), 2 if ov == CData.RIDGE else 1)
	for bk in blocks:
		var bw := CGrid.width() / sk + 1
		var ctr := (Vector2(float(int(bk) % bw), float(int(bk) / bw)) + Vector2(0.5, 0.5)) * opx
		if int(blocks[bk]) == 2:
			ridges.append_array(hill_mark(ctr, opx, 1))
		else:
			hills.append_array(hill_mark(ctr, opx, 0))
	_hill_segs = [hills, ridges]
	var t0 := Time.get_ticks_usec()
	var elev := PackedFloat32Array()
	elev.resize(CGrid.count())
	for c in CGrid.count():
		var ov2 := CGrid.terrain_override(c)
		elev[c] = 2.0 if ov2 == CData.RIDGE else (1.0 if ov2 >= 0 else 0.0)
	_shade_tex = ImageTexture.create_from_image(shade_image(elev, CGrid.width(), CGrid.height(), SHADE_BLUR * CGrid.s(), float(CGrid.s())))   # (blur and slope per map px: samples are a cell wide)
	_shade_ms = (Time.get_ticks_usec() - t0) / 1000.0
	var w := CGrid.width()
	for ri in Geo.ROADS.size():
		var cells := Geo.line_cells(Geo.road_line(ri), px, w, CGrid.height())
		var pts := PackedVector2Array()
		for k in cells.size():
			var c := cells[k]
			# Leave out the corner cells a diagonal run steps through (the
			# line reads straighter); keep both ends.
			if k > 0 and k < cells.size() - 1:
				var p0 := cells[k - 1]
				var p1 := cells[k + 1]
				if absi(p0 % w - p1 % w) == 1 and absi(p0 / w - p1 / w) == 1:
					continue
			pts.append(Vector2((c % w + 0.5) * px, (c / w + 0.5) * px))
		if pts.size() >= 2:
			_road_lines.append(road_curve(_thin(pts), ri))   # (the waver and the curve's vertices at the old cells' spacing)
	_track_lines = _cut_at_towns(_road_lines)
	_build_lanes()
	_build_coast_dressing()
	for vi in Geo.RIVERS.size():
		_river_lines.append(Geo.river_line(vi))
	var info := Geo.crossings()
	for id in CGrid.crossing_count():
		var cr := CGrid.crossing(id)
		var a := Vector2((CGrid.cx(int(cr[0])) + 0.5) * px, (CGrid.cy(int(cr[0])) + 0.5) * px)
		var b := Vector2((CGrid.cx(int(cr[1])) + 0.5) * px, (CGrid.cy(int(cr[1])) + 0.5) * px)
		var at := (a + b) * 0.5
		if id < info.size():
			var line: PackedVector2Array = _river_lines[int(info[id]["river"])]
			for k in line.size() - 1:
				var hit: Variant = Geometry2D.segment_intersects_segment(a, b, line[k], line[k + 1])
				if hit != null:
					at = hit
					break
		_cross_marks.append([at, (b - a).normalized(), int(cr[2])])


## A road as ink: a Catmull-Rom curve through its traced cell centres with a hand-drawn waver (a deterministic offset
## of at most ROAD_WAVER map px per vertex, from the road and vertex index only; the ends stay put).
static func road_curve(pts: PackedVector2Array, ri: int) -> PackedVector2Array:
	var w := PackedVector2Array()
	for k in pts.size():
		var p := pts[k]
		if k > 0 and k < pts.size() - 1:
			var h := ((ri + 1) * 73856093) ^ ((k + 1) * 19349663)
			h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
			var ux := float(h & 0xFF) / 255.0 - 0.5
			var uy := float((h >> 8) & 0xFF) / 255.0 - 0.5
			p += Vector2(ux, uy) * (2.0 * ROAD_WAVER)
		w.append(p)
	return Geo.catmull(w, 4)


## The road polylines with a gap round every settlement (the town models stand on the track).
static func _cut_at_towns(lines: Array) -> Array:
	var sites: Array = []
	for r in CData.region_count():
		var lvl := int(CData.REGIONS[r]["level"])
		var rad := TRACK_GAP_CITY if lvl >= CData.CITY else (TRACK_GAP_TOWN if lvl >= CData.TOWN else TRACK_GAP_VILLAGE)
		var c := CGrid.site(r)
		var px := float(CGrid.cell_px())
		sites.append([Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px), rad * rad])
	var out: Array = []
	for ln in lines:
		var run := PackedVector2Array()
		for p in ln:
			var inside := false
			for st in sites:
				if p.distance_squared_to(st[0]) < float(st[1]):
					inside = true
					break
			if inside:
				if run.size() >= 2:
					out.append(run)
				run = PackedVector2Array()
			else:
				run.append(p)
		if run.size() >= 2:
			out.append(run)
	return out


## The sea lanes (CData.SEA_LANES and SEA_LANE_EXITS) as smoothed curves through the sea (campaign/clanes.gd cells).
static func _build_lanes() -> void:
	_lane_lines = []
	_lane_polys = {}
	for i in CData.SEA_LANES.size():
		var ln := _resample(lane_curve(CLanes.lane(i), i), 4.0)
		if ln.size() >= 2:
			_lane_lines.append(ln)
			_lane_polys[i] = ln
	for i in CData.SEA_LANE_EXITS.size():
		var ln := _resample(lane_curve(CLanes.exit_lane(i), CData.SEA_LANES.size() + i), 4.0)
		if ln.size() >= 2:
			_lane_lines.append(ln)
			_lane_polys[CData.SEA_LANES.size() + i] = ln


## Lane id (CLanes: the port lanes, then the exits) as the smoothed curve drawn on the map, in map px ([] none).
static func lane_poly(id: int) -> PackedVector2Array:
	return _lane_polys.get(id, PackedVector2Array())


static func _cell_pt(c: int) -> Vector2:
	var px := float(CGrid.cell_px())
	return Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)


## True when map point p lies in open sea.
static func _sea_at(p: Vector2) -> bool:
	var px := float(CGrid.cell_px())
	# (2026-11-25) open sea in the rules AND drawn water: a lane's smoothing no longer cuts a cape or an islet the grid's cell calls sea
	return CLanes.is_open(CGrid.at(int(floor(p.x / px)), int(floor(p.y / px)))) and not Geo.on_land(p)


## The segment a-b runs through open sea with `clear` map px either side (the
## first and last `skip` px, at a port, are not checked).
static func _sea_line(a: Vector2, b: Vector2, clear: float, skip: float) -> bool:
	var d := b - a
	var dl := d.length()
	if dl < 0.001:
		return true
	var nrm := Vector2(-d.y, d.x) / dl
	var n := maxi(int(dl / 5.0), 1)
	for k in n + 1:
		var p := a + d * (float(k) / n)
		if _near_port(p, skip):
			continue
		if not _sea_at(p) or not _sea_at(p + nrm * clear) or not _sea_at(p - nrm * clear):
			return false
	return true


static var _lane_skip := 60.0   # map px at a port that the lane being smoothed does not check (lane_curve)
static var _port_pts: Array = []   # the two port points of the lane being smoothed


static func _near_port(p: Vector2, skip: float) -> bool:
	for q in _port_pts:
		if p.distance_to(q) < skip:
			return true
	return false


static func _chaikin(pts: PackedVector2Array, passes: int) -> PackedVector2Array:
	for _k in passes:
		pts = _smooth_open(pts)
	return pts


## A lane's route cells as a gentle curve (map px) that stays in the sea: the
## cells' centres cut down to the corners that are needed (straight sight lines
## over open water), the corners rounded (Chaikin); a lane that comes out
## straight bends a little to one side (a quadratic arc, the side alternating
## by lane `idx`, flipped if it would meet land). Falls back to the cells' own
## line when the curve would touch land.
static func lane_curve(cells: PackedInt32Array, idx: int) -> PackedVector2Array:
	var raw := PackedVector2Array()
	for c in cells:
		raw.append(_cell_pt(c))
	if raw.size() < 2:
		return raw
	var px := float(CGrid.cell_px() * CGrid.s())   # (2026-11-26: lane constants are map px of the 20 px cell the picture was tuned on)
	# (2026-11-26) the port's free stretch is three old cells, but at most a quarter of the lane's chord: a lane between
	# two ports 5 old cells apart (San Juan - San German, round the west end of Puerto Rico) had no stretch left to
	# check, and its curve ran straight over the cape
	var skip := minf(px * 3.0, raw[0].distance_to(raw[raw.size() - 1]) * 0.25)
	_lane_skip = skip
	_port_pts = [raw[0], raw[raw.size() - 1]]
	var clear := px * 0.45
	# Sight-line simplification.
	var pts := PackedVector2Array([raw[0]])
	var i := 0
	while i < raw.size() - 1:
		# as far as the sight line stays in open water
		# (found by doubling and bisecting: the sight lines are nearly monotonic along a route)
		var last := raw.size() - 1
		var lo := i + 1   # visible (adjacent cells always are)
		var hi := last + 1
		var stepj := 2
		while lo + stepj - 1 < last + 1 and lo + stepj - 1 <= last:
			if _sea_line(raw[i], raw[lo + stepj - 1], clear, skip):
				lo = lo + stepj - 1
				stepj *= 2
			else:
				hi = lo + stepj - 1
				break
		while hi - lo > 1:
			var mid := (lo + hi) / 2
			if _sea_line(raw[i], raw[mid], clear, skip):
				lo = mid
			else:
				hi = mid
		pts.append(raw[lo])
		i = lo
	if pts.size() == 2:
		var a := pts[0]
		var b := pts[1]
		var d := b - a
		var dl := d.length()
		var nrm := Vector2(-d.y, d.x) / maxf(dl, 0.001)
		var side := 1.0 if idx % 2 == 0 else -1.0
		for _try in 2:
			var ctl := (a + b) * 0.5 + nrm * (dl * 0.16 * side)   # (a quadratic's mid is half the control offset: 8 %)
			var curve := PackedVector2Array()
			for k in 25:
				var t := float(k) / 24.0
				curve.append(a * ((1.0 - t) * (1.0 - t)) + ctl * (2.0 * t * (1.0 - t)) + b * (t * t))
			if _curve_ok(curve, clear * 0.5):
				return curve
			side = -side
		if _curve_ok(pts, 0.0):
			return pts
		return _chaikin(_thin(raw), 2)
	for passes in [3, 2]:
		var sm := _chaikin(pts, passes)
		if _curve_ok(sm, clear * 0.5):
			return sm
	# (a smaller radius before the cells' own line: the corners of the sight-line route, cut once or twice, with and
	# without the clearance; then the route's cells at the old spacing, whose rounding is the 20 px game's)
	for passes in [3, 2, 1]:
		var sm := _chaikin(pts, passes)
		if _curve_ok(sm, 0.0):
			return sm
	var thin := _thin(raw)
	for passes in [3, 2]:
		var sm := _chaikin(thin, passes)
		if _curve_ok(sm, 0.0):
			return sm
	for passes in [2, 1]:
		var sm := _chaikin(raw, passes)
		if _curve_ok(sm, 0.0):
			return sm
	return _chaikin(thin, 1) if _curve_ok(_chaikin(thin, 1), 0.0) else raw


## A route's cell points at the old cells' spacing (every CGrid.s()th, the last kept), so the corner cutting of a
## fallback rounds over the same map distance as at 20 px.
static func _thin(raw: PackedVector2Array) -> PackedVector2Array:
	var k := CGrid.s()
	if k <= 1 or raw.size() <= k + 1:
		return raw
	var out := PackedVector2Array()
	for i in range(0, raw.size() - 1, k):
		out.append(raw[i])
	out.append(raw[raw.size() - 1])
	return out


## Every point of the curve lies in open sea (but near the ports), `clear` px to either side.
static func _curve_ok(curve: PackedVector2Array, clear: float) -> bool:
	var skip := _lane_skip
	var step := maxi(curve.size() / 120, 1)
	var k := 0
	while k < curve.size():
		var p := curve[k]
		if not _near_port(p, skip):
			if not _sea_at(p):
				return false
			if clear > 0.0 and k > 0 and k < curve.size() - 1:
				var nrm := (curve[k + 1] - curve[k - 1]).orthogonal().normalized() * clear
				if not _sea_at(p + nrm) or not _sea_at(p - nrm):
					return false
		k += step
	# Along every segment too (2026-11-26, 10 px cells): a corner the smoothing cuts can be 100 px long, and the land
	# under it (La Habana - Port Royal over Cuba's south coast, 4 old cells) lay between two samples.
	for j in curve.size() - 1:
		var a := curve[j]
		var b := curve[j + 1]
		var n := int(a.distance_to(b) / 4.0)
		for t in range(1, n):
			var q := a.lerp(b, float(t) / n)
			if not _near_port(q, skip) and not _sea_at(q):
				return false
	return true


## The polyline's points spaced `step` px apart along it (the ends kept).
static func _resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	if pts.size() < 2:
		return pts
	var out := PackedVector2Array([pts[0]])
	var acc := 0.0
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var seg := a.distance_to(b)
		while acc + seg >= step and seg > 0.0001:
			var t := (step - acc) / seg
			a = a.lerp(b, t)
			out.append(a)
			seg = a.distance_to(b)
			acc = 0.0
		acc += seg
	if out[out.size() - 1].distance_to(pts[pts.size() - 1]) > 0.01:
		out.append(pts[pts.size() - 1])
	return out


## A polyline cut into dashes: segment pairs for draw_multiline.
static func dash_polyline(pts: PackedVector2Array, dash: float, gap: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var on := true
	var left := dash
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var seg := a.distance_to(b)
		if seg < 0.0001:
			continue
		var dir := (b - a) / seg
		var pos := 0.0
		while pos < seg:
			var take := minf(left, seg - pos)
			if on:
				out.append(a + dir * pos)
				out.append(a + dir * (pos + take))
			pos += take
			left -= take
			if left <= 0.0001:
				on = not on
				left = dash if on else gap
	return out


## Crossing id at map point p (within `rad` map px of its glyph), -1 none.
static func crossing_near(p: Vector2, rad: float) -> int:
	_terrain_geometry()
	var best := -1
	var bd := rad
	for id in _cross_marks.size():
		var d := p.distance_to(_cross_marks[id][0])
		if d <= bd:
			bd = d
			best = id
	return best


## One Chaikin pass over an open polyline (ends kept).
static func _smooth_open(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	for i in pts.size() - 1:
		out.append(pts[i].lerp(pts[i + 1], 0.25))
		out.append(pts[i].lerp(pts[i + 1], 0.75))
	out.append(pts[pts.size() - 1])
	return out


## Relief image of an elevation field (w x h floats): blurred, lit from the
## north-west; transparent on flat ground, dark on south-east slopes, light
## on north-west ones, a faint warm tint with height.
static func shade_image(elev: PackedFloat32Array, w: int, h: int, blur := SHADE_BLUR, slope_k := 1.0) -> Image:
	var e := elev
	for _pass in 2:
		for horiz in 2:
			var o := PackedFloat32Array()
			o.resize(w * h)
			for y in h:
				for x in w:
					var sum := 0.0
					var n := 0
					for d in range(-blur, blur + 1):
						var xx := x + d if horiz == 0 else x
						var yy := y if horiz == 0 else y + d
						if xx >= 0 and yy >= 0 and xx < w and yy < h:
							sum += e[yy * w + xx]
							n += 1
					o[y * w + x] = sum / n
			e = o
	var light := Vector3(-1.0, -1.0, 1.1).normalized()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var dx := (e[y * w + mini(x + 1, w - 1)] - e[y * w + maxi(x - 1, 0)]) * 0.5
			var dy := (e[mini(y + 1, h - 1) * w + x] - e[maxi(y - 1, 0) * w + x]) * 0.5
			var nrm := Vector3(-dx * SHADE_SLOPE * slope_k, -dy * SHADE_SLOPE * slope_k, 1.0).normalized()
			var sh := clampf((nrm.dot(light) - light.z) * 2.2, -1.0, 1.0)
			var ht := clampf(e[y * w + x], 0.0, 2.0)
			var col := SHADE_LIGHT if sh > 0.0 else SHADE_DARK
			var a := absf(sh) * SHADE_ALPHA
			# warm tint with height: composite under the shade
			var ta := ht * SHADE_HEIGHT_A
			var oa := a + ta * (1.0 - a)
			var rgb := Color(col.r * a + SHADE_TINT.r * ta * (1.0 - a), col.g * a + SHADE_TINT.g * ta * (1.0 - a),
				col.b * a + SHADE_TINT.b * ta * (1.0 - a)) / maxf(oa, 0.001)
			img.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, oa))
	return img


static var _sample_tex: ImageTexture = null

## The key's hills row: a hill and a ridge shaded as on the map.
static func draw_shade_sample(ci: CanvasItem, rc: Rect2) -> void:
	if _sample_tex == null:
		var w := 16
		var h := 6
		var el := PackedFloat32Array()
		el.resize(w * h)
		for y in h:
			for x in w:
				el[y * w + x] = (1.0 if x >= 3 and x <= 5 and y >= 1 and y <= 4 else 0.0) \
					+ (2.0 if x >= 10 and x <= 12 and y >= 1 and y <= 4 else 0.0)
		_sample_tex = ImageTexture.create_from_image(shade_image(el, w, h))
	ci.draw_texture_rect(_sample_tex, rc, false)


## Hatch of a hill (kind 0: one chevron) or ridge (1: two) cell of size
## `px` centred on ctr: segment pairs for draw_multiline.
static func hill_mark(ctr: Vector2, px: float, kind: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var hw := px * (0.22 if kind == 0 else 0.26)
	var hh := px * (0.16 if kind == 0 else 0.22)
	var offs: Array = [Vector2(0, px * 0.08)] if kind == 0 else [Vector2(-px * 0.18, px * 0.12), Vector2(px * 0.18, px * 0.12)]
	for o in offs:
		var base: Vector2 = ctr + o
		out.append_array(PackedVector2Array([base + Vector2(-hw, 0), base + Vector2(0, -hh),
			base + Vector2(0, -hh), base + Vector2(hw, 0)]))
	return out


static func draw_hills(ci: CanvasItem, segs: PackedVector2Array, kind: int, lw: float) -> void:
	if segs.size() >= 2:
		ci.draw_multiline(segs, COL_HILL if kind == 0 else COL_RIDGE, HILL_W * lw, true)


static func draw_river(ci: CanvasItem, pts: PackedVector2Array, lw: float) -> void:
	ci.draw_polyline(pts, COL_RIVER, RIVER_W * lw, true)


static func draw_road(ci: CanvasItem, pts: PackedVector2Array, lw: float) -> void:
	if table_on():
		draw_track(ci, pts, lw)
		return
	# Relief style: the curve with a dark edge and the brown centre.
	ci.draw_polyline(pts, Color(0.16, 0.10, 0.04, 0.6), (ROAD_W + 1.5) * lw, true)
	ci.draw_polyline(pts, COL_ROAD, ROAD_W * lw, true)


## The table style's road: ink. A dark brown edge line with a lighter centre line in the table's brown.
static func draw_track(ci: CanvasItem, pts: PackedVector2Array, lw: float) -> void:
	var c := COL_TRACK
	ci.draw_polyline(pts, Color(c.r * 0.38, c.g * 0.34, c.b * 0.3, 0.62), (TRACK_CORE_W + 1.6) * lw, true)
	ci.draw_polyline(pts, Color(c.lightened(0.38), 0.9), (TRACK_CORE_W - 0.5) * lw, true)


## A ford: the river broken by three pale stepping stones along the step.
static func draw_ford(ci: CanvasItem, p: Vector2, dir: Vector2, lw: float) -> void:
	ci.draw_circle(p, 5.2 * lw, Color(0.2, 0.15, 0.08, 0.6))
	for k in [-1, 0, 1]:
		ci.draw_circle(p + dir * (3.1 * lw * k), 1.4 * lw, COL_FORD)


## A bridge: a short deck over the river along the step, dark edged.
static func draw_bridge(ci: CanvasItem, p: Vector2, dir: Vector2, lw: float) -> void:
	var half := dir * (6.5 * lw)
	ci.draw_line(p - half, p + half, Color(0.1, 0.07, 0.03, 0.9), 5.4 * lw, true)
	ci.draw_line(p - half, p + half, COL_BRIDGE.lightened(0.3), 3.2 * lw, true)


## A sea lane (dashed, pale) as a polyline through the sea.
static func draw_sea_lane_line(ci: CanvasItem, pts: PackedVector2Array, lw: float) -> void:
	var tbl := table_on()
	var segs := dash_polyline(pts, lane_dash(tbl) * lw, lane_gap(tbl) * lw)
	if segs.size() >= 2:
		if rhumb_on():
			ci.draw_multiline(segs, COL_RHUMB, RHUMB_W * lw, true)
		else:
			ci.draw_multiline(segs, COL_LANE_TABLE if tbl else COL_SEA_LANE, (LANE_TABLE_W if tbl else LANE_W) * lw, true)


## A ferry lane: a short-dashed warm line (the sea lanes' dashes are longer and pale blue) with a small barge glyph
## at the middle on the chart (relief) style.
static func draw_ferry_lane(ci: CanvasItem, pts: PackedVector2Array, lw: float, tbl: bool) -> void:
	var segs := dash_polyline(pts, Ferries.LANE_DASH * lw, Ferries.LANE_GAP * lw)
	if segs.size() >= 2:
		if tbl:
			ci.draw_multiline(segs, Color(0.05, 0.12, 0.2, 0.3), (LANE_TABLE_W + 2.2) * lw, true)
		ci.draw_multiline(segs, COL_FERRY_TABLE if tbl else COL_FERRY, (LANE_TABLE_W + 1.0 if tbl else LANE_W + 1.2) * lw, true)
	if not tbl and pts.size() >= 4:
		var m := pts.size() / 2
		var d := (pts[mini(m + 2, pts.size() - 1)] - pts[maxi(m - 2, 0)]).normalized()
		ci.draw_circle(pts[m], 8.5 * lw, Color(0.06, 0.14, 0.24, 0.55))
		Ferries.draw_barge(ci, pts[m], d, 0.42 * lw, Color(0.93, 0.87, 0.7))


## A sea lane (versions 1-5: straight, dotted, light blue) between two ports.
static func draw_sea_lane(ci: CanvasItem, p0: Vector2, p1: Vector2, lw: float) -> void:
	ci.draw_dashed_line(p0, p1, COL_SEA_LANE, LANE_W * lw, SEA_LANE_DASH * lw, true)


## Versions 1-5: a land route (dashed, brown) between two settlements.
static func draw_route(ci: CanvasItem, p0: Vector2, p1: Vector2, lw: float) -> void:
	ci.draw_dashed_line(p0, p1, COL_ROUTE, LANE_W * lw, ROUTE_DASH * lw, true)


## Version 6: an outline of this turn's reach (closed polyline).
static func draw_reach_edge(ci: CanvasItem, closed: PackedVector2Array, lw: float) -> void:
	ci.draw_polyline(closed, Color(0, 0, 0, 0.5), 4.5 * lw, true)
	ci.draw_polyline(closed, COL_REACH_EDGE, 2.4 * lw, true)


## Version 6: an outline of next turn's reach: dashed, light over a dark
## shadow (clearly visible on light land, unlike this turn's solid bright
## edge).
static func draw_next_edge(ci: CanvasItem, closed: PackedVector2Array, lw: float) -> void:
	draw_next_dashes(ci, next_dashes(closed, lw), lw)


## The dashes of a closed outline (dash and gap REACH_NEXT_DASH screen px,
## running on round the corners): segment pairs for draw_multiline.
static func next_dashes(closed: PackedVector2Array, lw: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var dash := REACH_NEXT_DASH * lw
	var t := 0.0  # position in the dash + gap period
	for i in closed.size() - 1:
		var a := closed[i]
		var b := closed[i + 1]
		var ln := a.distance_to(b)
		var s := 0.0
		while s < ln:
			var left := maxf((dash - t) if t < dash else (2.0 * dash - t), 0.01)
			var e := minf(s + left, ln)
			if t < dash:
				out.append(a.lerp(b, s / ln))
				out.append(a.lerp(b, e / ln))
			t = fmod(t + (e - s), 2.0 * dash)
			s = e
	return out


static func draw_next_dashes(ci: CanvasItem, segs: PackedVector2Array, lw: float) -> void:
	if segs.size() < 2:
		return
	ci.draw_multiline(segs, Color(0, 0, 0, 0.45), (REACH_NEXT_W + 2.0) * lw, true)
	ci.draw_multiline(segs, COL_REACH_NEXT, REACH_NEXT_W * lw, true)


## Version 5: a destination's fill (turns 0 this turn, 1 next; attack: an
## enemy region) at pulse phase a (0.1 - 0.4).
static func target_fill(attack: bool, turns: int, a: float) -> Color:
	var hc := Color(1, 1, 1, a) if not attack else Color(1.0, 0.35, 0.25, a + 0.1)
	if turns == 1:
		hc.a *= 0.4
	return hc


## Version 5: a destination's outline [colour, width (times lw)].
static func target_edge(attack: bool, turns: int) -> Array:
	var oc := Color(1, 1, 1, 0.9) if not attack else Color(1, 0.5, 0.4, 0.95)
	if turns >= 1:
		oc.a = 0.55 if turns == 1 else 0.3
	return [oc, 2.5 if turns == 0 else 1.6]


## Version 5: a neighbour the army cannot enter: a cross on its settlement.
static func draw_blocked_cross(ci: CanvasItem, c: Vector2, lw: float) -> void:
	var k := 9.0 * lw
	ci.draw_line(c + Vector2(-k, -k), c + Vector2(k, k), Color(0.1, 0.1, 0.1, 0.9), 2.5 * lw, true)
	ci.draw_line(c + Vector2(k, -k), c + Vector2(-k, k), Color(0.1, 0.1, 0.1, 0.9), 2.5 * lw, true)


## Version 6: the selected army's reach (this turn filled, next turn a
## dashed outline).
func _draw_reach(ci: CanvasItem, lw: float) -> void:
	if _union_mesh != null:
		ci.draw_mesh(_union_mesh, null, Transform2D.IDENTITY, Color(1, 1, 1, COL_REACH.a * 0.4))
	for lp in union_loops:
		var uc: PackedVector2Array = (lp as PackedVector2Array).duplicate()
		uc.append(lp[0])
		ci.draw_polyline(uc, Color(1.0, 0.98, 0.85, 0.35), 1.5 * lw, true)
	if reach_loops.is_empty():
		return
	if reach_rects.is_empty():
		if _reach_mesh != null:
			ci.draw_mesh(_reach_mesh, null, Transform2D.IDENTITY, COL_REACH)
	for rc in reach_rects:
		ci.draw_rect(rc, COL_REACH)
	if not is_equal_approx(_next_dashes_lw, lw):
		# Map redraws every frame while an army is selected: cut the dashes
		# again only when the zoom changes.
		_next_dashes = []
		_next_dashes_lw = lw
		for lp in next_loops:
			var closed: PackedVector2Array = (lp as PackedVector2Array).duplicate()
			closed.append(lp[0])
			_next_dashes.append(next_dashes(closed, lw))
	for segs in _next_dashes:
		draw_next_dashes(ci, segs, lw)
	for lp in reach_loops:
		var closed2: PackedVector2Array = (lp as PackedVector2Array).duplicate()
		closed2.append(lp[0])
		draw_reach_edge(ci, closed2, lw)
