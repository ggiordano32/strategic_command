extends Node2D
## The ground under the battle: one rectangle over the field drawn by
## terrain.gdshader from a height texture built once here from the sim's
## height grid (view only; reads sim.ter_h, never writes the sim).
##
## The sim grid has 4 m nodes; the texture doubles that to 2 m with a
## Catmull-Rom midpoint rule ((-a + 9b + 9c - d) / 16, separable), so the
## contours stay smooth when zoomed in. Hill shade is computed here from the
## same 2 m heights (light from the upper left) and stored in the blue
## channel; the shader interpolates it, so the shading has no facets. Valley
## floors (ground lower than the 24 m around it) are darkened a little in the
## same channel. Colours come from the map's ground palette
## (game/ground_palette.gd, sim.ter_info["palette"]); woods, settlement
## ground, streets, plaza and fields from the sim's vegetation grid go into a
## second, 4 m texture. The alpha channel of the height texture holds the
## grade (rock on steep ground), the shade also a thin lit crest along
## ridges. The ground decals outside a settlement (dirt tracks from the
## gates, ploughed fields; city_draw.gd plan_surround) are drawn by a child
## node over the ground, under everything else (this layer's z_index is
## below the others').

const Quality := preload("res://game/quality.gd")
const SHADER := preload("res://game/terrain.gdshader")
const GroundPalette := preload("res://game/ground_palette.gd")
const MapGen := preload("res://sim/mapgen.gd")
const WoodMask := preload("res://game/wood_mask.gd")
const CityDraw := preload("res://game/city_draw.gd")
const LandLayer := preload("res://game/land_layer.gd")
const BattleLook := preload("res://game/battle_look.gd")
const BoardView := preload("res://game/board_view.gd")
const TuftLayer := preload("res://game/tuft_layer.gd")
const TerrainNodes := preload("res://game/terrain_nodes.gd")
const Ground2 := preload("res://game/ground2.gd")
const Weather := preload("res://game/weather.gd")
const WaterLook := preload("res://game/water_look.gd")
const RIVER_PROFILE_M := 8.0   # a river is shallow at its banks and deepest this far in (the rivmap's alpha)
const CData := preload("res://campaign/cdata.gd")
const FieldSdf := preload("res://game/field_sdf.gd")
const NODE_M := 2.0                       # texture node spacing (metres)
const LIGHT := Vector3(-0.55, -0.7, 0.85) # from the upper left, fairly high
const RELIEF_EXAGGERATE := 3.4            # shading reads on gentle slopes too
const SHADE_K := 0.78                     # brightness range of the hill shading
const VALLEY_R := 12                      # nodes (24 m): valley = lower than the mean round it
const VALLEY_K := 0.09                    # shade per metre below that mean ...
const VALLEY_MAX := 0.28                  # ... at most
const CREST_R := 3                        # nodes (6 m): crest = higher than the mean round it
const CREST_K := 0.5                      # lit shade per metre above that mean (a thin line)
const CREST_MAX := 0.2
const GRADE_FULL := 0.8                   # grade stored as 255

var sim
var px_per_m := 10.0
var rect: ColorRect
var material_ref: ShaderMaterial
## Heights at 2 m nodes in metres (view use: tests, overlay hints).
var heights := PackedFloat32Array()
var nx := 2
var ny := 2
var build_ms := 0.0
var field_cells := 0   # the ground pass: cells with a field edge value in the vegmap's B (tests)


## The water palette key of a land battle of campaign region `reg` (-1: none, today's fallback on the ground palette).
static func water_for(reg: int, pal_id: int, wkind: int, snow: bool) -> String:
	var rk := ""
	var area := ""
	if reg >= 0 and reg < CData.REGIONS.size():
		rk = str(CData.REGIONS[reg].get("key", ""))
		area = str(CData.REGIONS[reg].get("area", ""))
	return WaterLook.choose(CData.pack, pal_id, wkind, rk, area, snow)


func setup(p_sim, p_px_per_m: float) -> void:
	sim = p_sim
	px_per_m = p_px_per_m
	rect = ColorRect.new()
	rect.size = Vector2(sim.field_w, sim.field_h) / 1024.0 * px_per_m
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	material_ref = ShaderMaterial.new()
	material_ref.shader = SHADER
	rect.material = material_ref
	BoardView.apply(material_ref)
	# The oblique view: the rectangle covers the field's board area; the shader finds the ground under each pixel.
	var bf := BoardView.board_field()
	rect.position = bf.position
	rect.size = bf.size
	add_child(rect)
	z_index = -2  # the ground, then the cover (tree layer, -1), then everything else
	var t0 := Time.get_ticks_usec()
	_build()
	if sim.city_on != 0 and sim.map_info.has("city"):
		var dec := _Decals.new()
		dec.plan = CityDraw.plan_surround(sim)
		dec.k = px_per_m
		dec.base = GroundPalette.get_palette(int(sim.ter_info.get("palette", 0)))["base"]
		dec.pal_i = int(sim.ter_info.get("palette", 0))
		dec.low = Quality.is_low()
		dec.board = BattleLook.is_diorama() and not ("--no-splat" in OS.get_cmdline_user_args())
		add_child(dec)
		BoardView.lift_node(dec, true)
		_decals = dec
	if sim.map_info.has("land"):
		# Cliffs and outcrops (landforms), over the ground and its decals.
		_land = LandLayer.new()
		_land.setup(sim, px_per_m, Quality.is_low())
		add_child(_land)
		BoardView.lift_node(_land, true)
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	apply_quality()
	_measure_from = Time.get_ticks_msec()
	_measure_frames = 0
	# The auto check (first seconds of a battle) only where it can mean something.
	_measuring = Quality.load_pref() == "auto" and not Quality.is_low() and DisplayServer.get_name() != "headless" \
		and not ("--no-quality-check" in OS.get_cmdline_user_args())
	set_process(_measuring)


var shade_mul := 1.0
var relief_k := RELIEF_EXAGGERATE
var valley_max := VALLEY_MAX   # valley (concave ground) darkening cap: the dark ring round hills came from this
var _decals: Node2D
var _tufts: Node2D
var _land: LandLayer
var _measuring := false
var _measure_from := 0
var _measure_frames := 0
var quality_low := false
var board_on := false   # the diorama look's terrain board (flock, felt, sand strips, resin)


## Graphics Low or High on the ground (the shader flag, the settlement
## surroundings' detail) and on the tree layer next door; cheap, applies live.
func apply_quality() -> void:
	quality_low = Quality.is_low()
	material_ref.set_shader_parameter("low", quality_low)
	# The terrain board (tabletop pass 2): flock on High and Low, tufts and the resin gloss on High only.
	# (The oblique view: the shader's tufts lie flat on the board, so they are off there and game/tuft_layer.gd stands them up.)
	material_ref.set_shader_parameter("tufts_on", board_on and not quality_low and false)
	var up_tufts := board_on and not quality_low
	if up_tufts and _tufts == null:
		_tufts = TuftLayer.new()
		_tufts.setup(sim, px_per_m)
		add_child(_tufts)
	if _tufts != null:
		_tufts.visible = up_tufts
	material_ref.set_shader_parameter("resin_on", board_on and not quality_low)
	if _decals != null and _decals.low != quality_low:
		_decals.low = quality_low
		_decals.queue_redraw()
	if _land != null:
		_land.set_low(quality_low)
	var par := get_parent()
	if par != null:
		var tl = par.get("trees")
		if tl != null and tl.has_method("apply_quality"):
			tl.apply_quality()
		var v3 = par.get("view3d")   # (a downgrade mid-battle reaches the 3D view too; this layer is hidden there, its _process runs)
		if v3 != null and v3.has_method("apply_quality"):
			v3.apply_quality()


## True while Graphics Auto's first-seconds check has not decided yet (the 3D resolution governor waits for it).
func measuring() -> bool:
	return _measuring


## The auto check's window starts again (the battle is playable: the setup's own slow frames never count against the device).
func restart_measure() -> void:
	_measure_from = Time.get_ticks_msec()
	_measure_frames = 0


## First MEASURE_S of a battle: under AUTO_FPS on average turns Low on for the
## session (the setting stays Auto) and says so.
func _process(_delta: float) -> void:
	_measure_frames += 1
	var el := Time.get_ticks_msec() - _measure_from
	if el < int(Quality.MEASURE_S * 1000.0):
		return
	_measuring = false
	set_process(false)
	var fps := _measure_frames * 1000.0 / maxf(el, 1.0)
	print("quality: first %.1f s averaged %.1f fps" % [el / 1000.0, fps])
	if fps < Quality.AUTO_FPS and Quality.load_pref() == "auto" and not Quality.session_low:
		Quality.session_low = true
		apply_quality()
		_toast("Graphics set to Low for speed: change in Settings")


func _toast(msg: String) -> void:
	var cl := CanvasLayer.new()
	cl.layer = 90
	var lb := Label.new()
	lb.text = msg
	lb.add_theme_font_size_override("font_size", 16)
	lb.add_theme_color_override("font_color", Color(1, 1, 1))
	var sbx := StyleBoxFlat.new()
	sbx.bg_color = Color(0.08, 0.1, 0.12, 0.85)
	sbx.set_corner_radius_all(6)
	sbx.set_content_margin_all(8)
	lb.add_theme_stylebox_override("normal", sbx)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 24)
	lb.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cl.add_child(lb)
	add_child(cl)
	get_tree().create_timer(5.0).timeout.connect(cl.queue_free)


func _build() -> void:
	var m := material_ref
	m.set_shader_parameter("grid_px", 50.0 * px_per_m)
	m.set_shader_parameter("ppm", px_per_m)
	var pal := GroundPalette.get_palette(int(sim.ter_info.get("palette", 0)))
	var base: Color = pal["base"]
	var line: Color = pal["line"]
	m.set_shader_parameter("base_col", Vector3(base.r, base.g, base.b))
	m.set_shader_parameter("low_col", _v3(pal["low"]))
	m.set_shader_parameter("high_col", _v3(pal["high"]))
	m.set_shader_parameter("line_col", Vector4(line.r, line.g, line.b, line.a))
	m.set_shader_parameter("major_col", Vector4(line.r * 0.8, line.g * 0.8, line.b * 0.8, minf(line.a * 1.55, 0.6)))
	# Painterly: a softer, realistic hill shade (no dark band round hills); diorama (in _splat): a sculpted board.
	shade_mul = 0.8
	relief_k = 4.2
	valley_max = 0.07
	_splat(m, int(sim.ter_info.get("palette", 0)))
	m.set_shader_parameter("patch_k", 0.85)
	m.set_shader_parameter("patch_a", pal["lush"])
	m.set_shader_parameter("patch_b", pal["dry"])
	m.set_shader_parameter("rock_col", _v3(pal["rock"]))
	m.set_shader_parameter("sand_col", _v3(pal["sand"]))
	# The painterly ground: earth patches tinted from the base and the sand, the crowns from the palette's trees.
	var ec: Color = base.lerp(pal["sand"], 0.45) * 0.92
	m.set_shader_parameter("earth_col", Vector3(ec.r, ec.g, ec.b))
	var tcols: Array = pal["trees"]
	var ca: Color = tcols[0]
	var cb: Color = tcols[mini(1, tcols.size() - 1)]
	m.set_shader_parameter("crown_a", Vector3(ca.r, ca.g, ca.b) * 1.3)
	m.set_shader_parameter("crown_b", Vector3(cb.r, cb.g, cb.b) * 1.3)
	m.set_shader_parameter("wood_col", Vector3(base.r * 0.55, base.g * 0.68, base.b * 0.5))
	m.set_shader_parameter("pave_col", Vector3(base.r * 0.4 + 0.33, base.g * 0.35 + 0.33, base.b * 0.3 + 0.3))
	m.set_shader_parameter("field_col", Vector3(minf(base.r * 0.6 + 0.38, 1.0), minf(base.g * 0.55 + 0.36, 1.0), base.b * 0.5 + 0.18))
	_build_veg()
	if sim.ter_on == 0:
		var img0 := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		img0.fill(Color8(0, 0, 128, 255))
		m.set_shader_parameter("hmap", ImageTexture.create_from_image(img0))
		m.set_shader_parameter("hmap_size", Vector2i(2, 2))
		m.set_shader_parameter("terrain_on", false)
		return
	heights = TerrainNodes.build(sim)   # (one copy with the oblique view's lift field, board_view.gd)
	nx = TerrainNodes.nx
	ny = TerrainNodes.ny
	var lo := heights[0]
	var hi := heights[0]
	var sum := 0.0
	for v in heights:
		lo = minf(lo, v)
		hi = maxf(hi, v)
		sum += v
	var range_m := maxf(hi - lo, 0.01)
	var valley := _mean_diff(VALLEY_R)
	var crest := _mean_diff(CREST_R)
	var light := LIGHT.normalized()
	var flat_l := light.z
	var bytes := PackedByteArray()
	bytes.resize(nx * ny * 4)
	var inv := 1.0 / (2.0 * NODE_M)
	for j in ny:
		var jm := maxi(j - 1, 0)
		var jp := mini(j + 1, ny - 1)
		for i in nx:
			var k := j * nx + i
			var h := heights[k]
			var q := int(round((h - lo) / range_m * 65535.0))
			var gx := (heights[j * nx + mini(i + 1, nx - 1)] - heights[j * nx + maxi(i - 1, 0)]) * inv
			var gy := (heights[jp * nx + i] - heights[jm * nx + i]) * inv
			var n := Vector3(-gx * relief_k, -gy * relief_k, 1.0).normalized()
			var s := n.dot(light) / flat_l - 1.0
			s -= minf(maxf(valley[k], 0.0) * VALLEY_K, valley_max)
			s += minf(maxf(-crest[k], 0.0) * CREST_K, CREST_MAX)
			var o4 := k * 4
			bytes[o4] = q >> 8
			bytes[o4 + 1] = q & 255
			bytes[o4 + 2] = clampi(int(round(128.0 + s * 160.0)), 0, 255)
			bytes[o4 + 3] = clampi(int(round(sqrt(gx * gx + gy * gy) / GRADE_FULL * 255.0)), 0, 255)
	var img := Image.create_from_data(nx, ny, false, Image.FORMAT_RGBA8, bytes)
	m.set_shader_parameter("hmap", ImageTexture.create_from_image(img))
	m.set_shader_parameter("hmap_size", Vector2i(nx, ny))
	m.set_shader_parameter("texel_px", NODE_M * px_per_m)
	m.set_shader_parameter("h_range_m", range_m)
	m.set_shader_parameter("shade_k", SHADE_K * shade_mul)
	# Rock above a notional tree line, on hill maps only (a relief of 14 m
	# or more): the top fifth of the range.
	m.set_shader_parameter("tree_line", 0.8 if range_m >= 14.0 else 2.0)
	# The tint spans the map's own relief, so low and high ground read
	# apart on gentle maps too.
	m.set_shader_parameter("tint_span_m", clampf(range_m * 0.55, 5.0, 22.0))
	# Heights in the texture start at lo (0 for sim maps).
	m.set_shader_parameter("h_mid_m", sum / heights.size() - lo)
	m.set_shader_parameter("h_base_m", _commonest(lo) - lo)
	m.set_shader_parameter("terrain_on", true)


## Splatted ground (diorama look): the tiling tiles, with mipmaps made here (the imports have none);
## the contour lines and the 50 m grid fade back (a board, not a survey map).
func _splat(m: ShaderMaterial, pal_i: int) -> void:
	var diorama := BattleLook.is_diorama() and not ("--no-splat" in OS.get_cmdline_user_args())
	m.set_shader_parameter("splat_on", diorama)
	board_on = diorama
	m.set_shader_parameter("board", diorama)
	if not diorama:
		return
	var dry := pal_i == MapGen.PAL_ARID or pal_i == MapGen.PAL_DRY
	if Ground2.enabled():
		# the ground pass: eight 512 px tiles at their true scale (game/ground2.gd), the shader's `ground2` branches on
		m.set_shader_parameter("tile_array", Ground2.tile_array("dry" if dry else "grass"))
		m.set_shader_parameter("grass_mean", Ground2.DRY_MEAN if dry else Ground2.GRASS_MEAN)
		m.set_shader_parameter("ground2", true)
	else:
		m.set_shader_parameter("tile_array", _tile_array("dry" if dry else "grass"))
		m.set_shader_parameter("grass_mean", Vector3(0.62, 0.565, 0.335) if dry else Vector3(0.39, 0.49, 0.235))
	m.set_shader_parameter("splat_sat", 1.12)
	# Sculpted board: a clear NW hill shade from the height field, no valley darkening (that was the dark
	# ring round every hill), stepped contour bands like layered foam and a slope tone.
	shade_mul = 0.95
	relief_k = 5.5
	valley_max = 0.0
	m.set_shader_parameter("terrace", 1.0)
	m.set_shader_parameter("grid_alpha", 0.0)
	var lc: Vector4 = m.get_shader_parameter("line_col")
	m.set_shader_parameter("line_col", Vector4(lc.x, lc.y, lc.z, lc.w * 0.45))
	var mc: Vector4 = m.get_shader_parameter("major_col")
	m.set_shader_parameter("major_col", Vector4(mc.x, mc.y, mc.z, mc.w * 0.55))


## The ground tiles as the layers of one texture array (grass or dry grass, dirt, rock, sand, plough: the order the
## shader reads), each with the mipmaps made here; one texture unit instead of five (the phones' 16, shader_budget_test).
static func _tile_array(first: String) -> Texture2DArray:
	var imgs: Array[Image] = []
	for n in [first, "dirt", "rock", "sand", "plough"]:
		var img := (load("res://assets/battlekit/ground/%s.png" % n) as Texture2D).get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGB8)
		img.generate_mipmaps()
		imgs.append(img)
	var t := Texture2DArray.new()
	t.create_from_images(imgs)
	return t


static func _v3(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


## The mean height within r nodes round each 2 m node minus its own height
## (metres; positive in a hollow, negative on a crest): two separable box
## blurs with running sums.
func _mean_diff(r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(nx * ny)
	for j in ny:
		var row := j * nx
		var acc := 0.0
		var cnt := 0
		for i in mini(r, nx):
			acc += heights[row + i]
			cnt += 1
		for i in nx:
			if i + r < nx:
				acc += heights[row + i + r]
				cnt += 1
			if i - r - 1 >= 0:
				acc -= heights[row + i - r - 1]
				cnt -= 1
			tmp[row + i] = acc / cnt
	var out := PackedFloat32Array()
	out.resize(nx * ny)
	for i in nx:
		var acc2 := 0.0
		var cnt2 := 0
		for j in mini(r, ny):
			acc2 += tmp[j * nx + i]
			cnt2 += 1
		for j in ny:
			if j + r < ny:
				acc2 += tmp[(j + r) * nx + i]
				cnt2 += 1
			if j - r - 1 >= 0:
				acc2 -= tmp[(j - r - 1) * nx + i]
				cnt2 -= 1
			out[j * nx + i] = acc2 / cnt2 - heights[j * nx + i]
	return out


## A West open town (phase W; view only): its 4 m cells within about 8 m of a house, a road or the
## plaza (1), the rest of the town's band left green between (0); empty for any other map.
func _west_built(vw: int, vh: int) -> PackedByteArray:
	var out := PackedByteArray()
	if sim.city_on == 0 or not (sim.map_info is Dictionary) or not MapGen.west_kit(sim.map_info.get("city", {})):
		return out
	out.resize(vw * vh)
	var veg: PackedByteArray = sim.veg
	var obs: PackedByteArray = sim.obs
	var ow: int = sim.ob_w
	var oh: int = sim.ob_h
	for j in vh:
		for i in vw:
			var k := j * vw + i
			var hit := (veg[k] & (MapGen.V_ROAD | MapGen.V_PLAZA)) != 0
			if not hit and obs.size() == ow * oh:
				for dj in 2:
					for di in 2:
						var ii := i * 2 + di
						var jj := j * 2 + dj
						if ii < ow and jj < oh and obs[jj * ow + ii] == MapGen.C_BUILDING:
							hit = true
			out[k] = 1 if hit else 0
	# (The native lesson's ring village: its whole inside is a trodden earth floor, only the back lots' gaps green.)
	var wring := int((sim.map_info.get("city", {}) as Dictionary).get("wring", 0)) != 0
	for it in (4 if wring else 2):
		var nxt := out.duplicate()
		for j in vh:
			for i in vw:
				if out[j * vw + i] != 0:
					continue
				if (i > 0 and out[j * vw + i - 1] != 0) or (i < vw - 1 and out[j * vw + i + 1] != 0) \
						or (j > 0 and out[(j - 1) * vw + i] != 0) or (j < vh - 1 and out[(j + 1) * vw + i] != 0):
					nxt[j * vw + i] = 1
		out = nxt
	return out


## The trodden-ground channel (G) of a West town blurred over about 1.5 cells (a 3-cell box, two passes), so the
## 4 m cells of a yard leave no edge; the sampler's bilinear filter does the rest (view only).
func _soften_trodden(bytes: PackedByteArray, vw: int, vh: int) -> void:
	var w := [0.25, 1.0, 1.0, 1.0, 0.25]
	var src := PackedFloat32Array()
	src.resize(vw * vh)
	for k in vw * vh:
		src[k] = float(bytes[k * 4 + 1])
	for pass_i in 2:
		var dst := PackedFloat32Array()
		dst.resize(vw * vh)
		for j in vh:
			for i in vw:
				var acc := 0.0
				var wt := 0.0
				for t in 5:
					var ii := i + t - 2 if pass_i == 0 else i
					var jj := j if pass_i == 0 else j + t - 2
					if ii < 0 or jj < 0 or ii >= vw or jj >= vh:
						continue
					acc += src[jj * vw + ii] * w[t]
					wt += w[t]
				dst[j * vw + i] = acc / wt
		src = dst
	for k in vw * vh:
		bytes[k * 4 + 1] = clampi(int(src[k] + 0.5), 0, 255)


var water_key := ""   # the water palette chosen for this map (game/water_look.gd)
var region := -1   # the campaign region's index the battle was built from (scenario "region"; -1: none), for the water's palette


## The sea's distance from the shore into the seamap's alpha (metres / 240 as a byte, 0 on land; second pass 2026-11-26: it was
## metres / 80, so the open sea never left the pale tones): a chamfer distance over the 4 m cells, taken from the cell's centre (the
## first water cell reads 2 m: half a cell from the cell edge the sim's shore lies on). A quay or a sea wall (land that is urban, road
## or plaza beside the water: ships moor there, the water is already deep) counts as QUAY_M metres from a beach, so the ramp starts
## at the mid tone there instead of the pale band.
const QUAY_M := 100.0
const SEA_DIST_M := 240.0


func _sea_distance(sb: PackedByteArray, vw: int, vh: int, veg: PackedByteArray) -> void:
	var d := PackedFloat32Array()
	d.resize(vw * vh)
	for k in vw * vh:
		d[k] = 1.0e6 if sb[k * 4] != 0 else 0.0
	for j in vh:
		for i in vw:
			var k := j * vw + i
			if sb[k * 4] != 0 or (veg[k] & (MapGen.V_URBAN | MapGen.V_ROAD | MapGen.V_PLAZA)) == 0:
				continue
			if (i > 0 and sb[(k - 1) * 4] != 0) or (i < vw - 1 and sb[(k + 1) * 4] != 0) \
					or (j > 0 and sb[(k - vw) * 4] != 0) or (j < vh - 1 and sb[(k + vw) * 4] != 0):
				d[k] = QUAY_M
	for j in vh:
		for i in vw:
			var k := j * vw + i
			if d[k] == 0.0:
				continue
			var v := d[k]
			if i > 0:
				v = minf(v, d[k - 1] + 4.0)
			if j > 0:
				v = minf(v, d[k - vw] + 4.0)
				if i > 0:
					v = minf(v, d[k - vw - 1] + 5.66)
				if i < vw - 1:
					v = minf(v, d[k - vw + 1] + 5.66)
			d[k] = v
	for j in range(vh - 1, -1, -1):
		for i in range(vw - 1, -1, -1):
			var k := j * vw + i
			if d[k] == 0.0:
				continue
			var v := d[k]
			if i < vw - 1:
				v = minf(v, d[k + 1] + 4.0)
			if j < vh - 1:
				v = minf(v, d[k + vw] + 4.0)
				if i < vw - 1:
					v = minf(v, d[k + vw + 1] + 5.66)
				if i > 0:
					v = minf(v, d[k + vw - 1] + 5.66)
			d[k] = v
	for k in vw * vh:
		var m_dist := d[k] - 2.0 if d[k] > 0.0 else 0.0
		# (the board's edge counts as open water: the sea goes on past the map)
		sb[k * 4 + 3] = clampi(int(m_dist / SEA_DIST_M * 255.0 + 0.5), 0, 255)


## Ground features texture from the sim's 4 m vegetation grid.
func _build_veg() -> void:
	var m := material_ref
	var vw: int = sim.veg_w
	var vh: int = sim.veg_h
	if sim.map_on == 0 or vw <= 0 or vh <= 0 or sim.veg.size() < vw * vh:
		m.set_shader_parameter("veg_on", false)
		return
	var bytes := PackedByteArray()
	bytes.resize(vw * vh * 4)
	var veg: PackedByteArray = sim.veg
	var built := _west_built(vw, vh)
	var wring := not built.is_empty() and int((sim.map_info.get("city", {}) as Dictionary).get("wring", 0)) != 0
	for k in vw * vh:
		var b := veg[k]
		var o := k * 4
		bytes[o] = (b & MapGen.V_DENS) * 85
		bytes[o + 1] = 255 if (b & MapGen.V_URBAN) != 0 else 0
		if not built.is_empty() and bytes[o + 1] != 0 and built[k] == 0:
			bytes[o + 1] = 120 if wring else 70  # (a West town: only the built-up ground is trodden; yards and gardens between)
		bytes[o + 2] = 255 if (b & MapGen.V_FIELD) != 0 else 0
		bytes[o + 3] = 255 if (b & MapGen.V_PLAZA) != 0 else (130 if (b & MapGen.V_ROAD) != 0 else 0)
	if not built.is_empty():
		_soften_trodden(bytes, vw, vh)
	if Ground2.enabled() and BattleLook.is_diorama() and not ("--no-splat" in OS.get_cmdline_user_args()):
		# the ground pass (the splatted ground's, as `_splat` sets `ground2`): B the fields as a signed distance, A their kind and row direction (game/field_sdf.gd); the old street / plaza A is
		# dropped (a town's streets and plaza come from its street texture, game/city_streets.gd)
		field_cells = FieldSdf.build(bytes, vw, vh, veg, CityDraw.plan_surround(sim), int(sim.ter_hash) & 0xFFFFFF, sim)
		m.set_shader_parameter("g2_fa", true)
	m.set_shader_parameter("trod_soft", not built.is_empty())
	m.set_shader_parameter("trod_floor", 1.0 if wring else 0.0)
	var img := Image.create_from_data(vw, vh, false, Image.FORMAT_RGBA8, bytes)
	m.set_shader_parameter("vegmap", ImageTexture.create_from_image(img))
	m.set_shader_parameter("woodmap", ImageTexture.create_from_image(WoodMask.for_sim(sim).image()))
	m.set_shader_parameter("veg_size_px", Vector2(vw, vh) * 4.0 * px_per_m)
	m.set_shader_parameter("veg_on", true)
	# The sea and a ditch (settlement maps only): a second small texture,
	# R sea, G ditch; nothing is bound on other maps.
	var any := false
	var sb := PackedByteArray()
	sb.resize(vw * vh * 4)
	for k in vw * vh:
		var b2 := veg[k]
		if (b2 & MapGen.V_WATER) != 0 and sim.riv_on == 0:
			sb[k * 4] = 255
			any = true
		if (b2 & MapGen.V_DITCH) != 0:
			sb[k * 4 + 1] = 255
			any = true
	if any:
		# Wet sand: land cells beside the sea, two cells deep (B).
		for j in vh:
			for i in vw:
				var q := j * vw + i
				if sb[q * 4] != 0:
					continue
				var near := 0
				for dj in range(-2, 3):
					var jj := j + dj
					if jj < 0 or jj >= vh:
						continue
					for di in range(-2, 3):
						var ii := i + di
						if ii < 0 or ii >= vw or sb[(jj * vw + ii) * 4] == 0:
							continue
						near = maxi(near, 255 - (maxi(absi(di), absi(dj)) - 1) * 110)
				sb[q * 4 + 2] = near
	var base: Color = GroundPalette.get_palette(int(sim.ter_info.get("palette", 0)))["base"]
	if any or sim.riv_on != 0:
		# The water of its place (game/water_look.gd): the palette from the pack, the ground, the kind of water and the weather.
		var wspec: Dictionary = Weather.spec(Weather.current)
		var pal_id := int(sim.ter_info.get("palette", 0))
		var wkind := WaterLook.RIVER if sim.riv_on != 0 else WaterLook.SEA
		var city: Dictionary = (sim.map_info.get("city", {}) as Dictionary) if any else {}
		if any and int(city.get("west", 0)) != 0 and int(city.get("plan", -1)) == MapGen.PLAN_OPPIDUM:
			wkind = WaterLook.LAKE   # (the natives' oppidum on its shore: the lake of Tayasal)
		water_key = water_for(region, pal_id, wkind, float(wspec["cover"]) > 0.0)
		WaterLook.apply_land(m, water_key)
		WaterLook.apply_sky(m, wspec)
		m.set_shader_parameter("wl_wind", Vector2(0.82, 0.57).normalized())   # (a fixed breeze: the land battle has no wind of its own)
	# (Lost in the 2026-10-10 visual upgrade, so the sea and the ditch were
	# drawn as plain ground: restored with the landforms.)
	m.set_shader_parameter("sea_on", any)
	if any:
		_sea_distance(sb, vw, vh, veg)
		var simg := Image.create_from_data(vw, vh, false, Image.FORMAT_RGBA8, sb)
		m.set_shader_parameter("seamap", ImageTexture.create_from_image(simg))
	# A river crossing: the water and the ford's shallows, 1 m texels, each
	# a soft coverage of the river's own line (MapGen.river_cy; the sim's
	# 2 m cells lie within a metre of the drawn bank).
	m.set_shader_parameter("riv_on", sim.riv_on != 0)
	m.set_shader_parameter("wl_flow", Vector2(1.0, 0.0) if sim.riv_on != 0 else Vector2.ZERO)   # (the river runs along the map's x)
	if sim.riv_on != 0:
		var g: Dictionary = sim.riv
		var rl: Dictionary = sim.map_info["river"]
		var fw_m: int = sim.field_w / 1024
		var fh_m: int = sim.field_h / 1024
		var hw := float(int(g["hw"]))
		var fx0 := float(int(rl["x0"]))
		var fx1 := float(int(rl["x1"]))
		var ford_k := int(rl["kind"]) == 0
		var rb := PackedByteArray()
		rb.resize(fw_m * fh_m * 4)
		for i in fw_m:
			var cy := MapGen.river_cy(g, i) / 100.0
			var xm := i + 0.5
			var band := clampf(minf(xm - fx0, fx1 - xm) + 0.5, 0.0, 1.0) if ford_k else 0.0
			var j0 := maxi(int(cy - hw) - 8, 0)
			var j1 := mini(int(cy + hw) + 9, fh_m)
			for j in range(j0, j1):
				var d := absf(j + 0.5 - cy) - hw  # metres outside the water (negative inside)
				var cov := clampf(0.5 - d / 2.0, 0.0, 1.0)
				var k := (j * fw_m + i) * 4
				rb[k] = int(cov * (1.0 - band) * 255.0)
				rb[k + 1] = int(cov * band * 255.0)
				if d < 0.0:
					# A: metres inside the bank over RIVER_PROFILE_M, the shallow margins and the deeper middle (the shader's depth profile)
					rb[k + 3] = int(clampf(-d / RIVER_PROFILE_M, 0.0, 1.0) * 255.0)
				if d > 0.0:
					rb[k + 2] = int(clampf(1.0 - d / 4.0, 0.0, 1.0) * 255.0)
		var rimg := Image.create_from_data(fw_m, fh_m, false, Image.FORMAT_RGBA8, rb)
		m.set_shader_parameter("rivmap", ImageTexture.create_from_image(rimg))
		m.set_shader_parameter("riv_size_px", Vector2(fw_m, fh_m) * px_per_m)
		m.set_shader_parameter("ford_col", Vector3(0.40 + base.r * 0.25, 0.48 + base.g * 0.2, 0.46 + base.b * 0.15))


## The most common height (to 0.1 m): the plain, if the map has one.
func _commonest(lo: float) -> float:
	var hist := {}
	var best := 0
	var best_n := 0
	for v in heights:
		var b := int(floor((v - lo) * 10.0))
		var c: int = hist.get(b, 0) + 1
		hist[b] = c
		if c > best_n or (c == best_n and b < best):
			best = b
			best_n = c
	return lo + (best + 0.5) / 10.0


## Ground height in metres at a world pixel position (view use).
func height_m_at(p: Vector2) -> float:
	if sim == null or sim.ter_on == 0:
		return 0.0
	var x := int(p.x / px_per_m * 1024.0)
	var y := int(p.y / px_per_m * 1024.0)
	return sim.height_at(x, y) / 1024.0


## Ground decals outside a settlement (city_draw.gd plan_surround): dirt
## tracks from the gates to the map edge and ploughed fields, over the ground
## shader and under everything else. Drawn once.
class _Decals extends Node2D:
	var plan: Dictionary = {}
	var k := 10.0
	var base := Color(0.3, 0.4, 0.2)
	var pal_i := 0
	var low := false
	var board := false

	func _draw() -> void:
		CityDraw.draw_surround(self, plan, k, Vector2.ZERO, base, pal_i, low, board)
