extends Node2D
## Renders all soldiers with two MultiMeshInstance2D nodes (corpses below,
## living above) that share one MultiMesh, and missiles in flight with one
## more MultiMesh. Artillery engines are extra instances of the soldier
## MultiMesh (after the soldiers, state 6 = working, 7 = wrecked or
## abandoned), so they cost no extra draw call. Per tick the sim's packed
## int arrays reach the GPU with native calls only, by one of two paths:
##
## - texture (the default, cheapest): the arrays are copied as raw bytes
##   into a data texture that the vertex shaders read (soldiers.gdshader,
##   projectiles.gdshader);
## - CPU-fed (the compatible fallback): the arrays are converted to floats
##   and interleaved into the MultiMesh buffers, one bulk upload per tick
##   (soldiers_cpu.gdshader, projectiles_cpu.gdshader), for devices whose
##   WebGL draws nothing from a texture read in the vertex stage (Chrome on
##   an Adreno 650 tablet, 2026-10-08).
##
## Units whose type has a sprite_set draw from the Blender-rendered atlas
## (assets/sprites, tools/sprites), recoloured by their faction's palette
## and animated in the shaders from each man's state and the view clock
## (see soldiers.gdshaderinc); the rest keep the procedural `_make_atlas`.
##
## Both draw the same pixels (see soldiers.gdshaderinc). The battle's
## self-check (`_probe`) switches to the CPU-fed path when the texture path
## draws nothing and remembers it in user://settings.cfg [video] soldiers.

const SHADER := preload("res://game/soldiers.gdshader")
const PR_SHADER := preload("res://game/projectiles.gdshader")
const SHADER_CPU := preload("res://game/soldiers_cpu.gdshader")
const BASE_SHADER := preload("res://game/soldier_bases.gdshader")
const BASE_SHADER_CPU := preload("res://game/soldier_bases_cpu.gdshader")
const PR_SHADER_CPU := preload("res://game/projectiles_cpu.gdshader")
## The oblique view (tabletop pass 3, game/board_view.gd): upright figures from game/sprite_ob.gd, the men drawn in a
## per-tick order (nearer over farther): the texture path through block 9 (the men sorted by ground y with native
## calls: a 64-bit key y << 32 | index), the CPU-fed path by reordering its buffer a unit at a time (units by their
## centre's y; a unit facing the camera has its rows reversed, its rear rank drawn first). His wall walk's height lifts
## a man on a wall (the texture path: block 8 + 64 x dm; the CPU path: the sprite column + 16 x dm). A man of a unit
## going up or down a stone wall's stair is lifted by his own place on its flight instead (_stair_lift; docs/design/
## art_pipeline.md "Stone stairs": the texture path's block 10, per man; the CPU path his own sprite column).
const SHADER_OB := preload("res://game/soldiers_ob.gdshader")
const SHADER_OB_CPU := preload("res://game/soldiers_ob_cpu.gdshader")
const BASE_SHADER_OB := preload("res://game/soldier_bases_ob.gdshader")
const BASE_SHADER_OB_CPU := preload("res://game/soldier_bases_ob_cpu.gdshader")
const PR_SHADER_OB := preload("res://game/projectiles_ob.gdshader")
const PR_SHADER_OB_CPU := preload("res://game/projectiles_ob_cpu.gdshader")
const BoardView := preload("res://game/board_view.gd")
const SeaShip3D := preload("res://game/sea_ship3d.gd")
const BattleKit := preload("res://game/battlekit.gd")
const MapGen := preload("res://sim/mapgen.gd")
const SpriteOb := preload("res://game/sprite_ob.gd")
const UT := preload("res://sim/unit_types.gd")
const CityDraw := preload("res://game/city_draw.gd")
const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const CData := preload("res://campaign/cdata.gd")
## The sprite atlas pair (loaded, not preloaded: tools/check_scripts.sh
## parses scripts in a copy of the project without the imported assets).
const ATLAS_SHADE_PATH := "res://assets/sprites/atlas_shade.png"
const ATLAS_MASK_PATH := "res://assets/sprites/atlas_mask.png"
const TEX_W := 1024
const BLOCKS := 9
const PR_BLOCKS := 10   # block 9: the missile's firing height (dm) + 1024 x its landing height (dm)
## CPU-fed MultiMesh buffer: floats per instance (2D transform 8, custom 4)
## and where each field goes (the shaders read them through MODEL_MATRIX:
## [3].xy = floats 3, 7; [0].xy = 0, 4; [1].xy = 1, 5; INSTANCE_CUSTOM = 8-11).
const STRIDE := 12
const C_CUR_X := 3
const C_CUR_Y := 7
const C_PREV_X := 0
const C_PREV_Y := 4
const C_A := 1     # facing (soldiers), t0 (missiles)
const C_B := 5     # state (soldiers), t1 (missiles)
const C_SPRITE := 8
const C_FLAGS := 9
const C_LOOK := 10   # sprite set + 64 x palette (per unit run; engines: engine set + 64 x palette)
const C_IDX := 11    # the instance's index (the man's animation phase)
## Per-unit flag bits (both paths; see soldiers.gdshaderinc).
const F_SHOOT := 8   # aiming: a fire target held
const F_FIRED := 16  # a gun shot in the last FLASH_TICKS ticks (the muzzle flash frame)
const F_GUN := 32    # a powder-weapon unit (its attack frame 1 is the flash)
const F_CROUCH := 64  # suppression's stand-in crouch (2026-11-06): + F_CROUCH x level (1 suppressed, 2 pinned; the CPU flags
                      # and the 3D view; the texture path: block 8 + CROUCH_B8 x level); soldiers.gdshaderinc crouch_ob
const CROUCH_B8 := 1048576
const FLASH_TICKS := 3   # 0.3 s at 10 ticks a second
## Where the last gun shot of each unit is noted (the overlay's missile walk
## writes `shot_t`: the sim tick of the unit's last gun shot, view only).
var shot_src
const PR_STEP := 256

## Drawn heading (view only; see soldiers.gdshaderinc and `_update_yaw`).
## A formed man whose own movement is large is drawn facing it: a man moved
## YAW_LARGE_D (0.6 m) over the last YAW_WIN ticks (0.5 s) and either his unit
## has an order or his place is YAW_LARGE_P (8 m) away; the heading is turned
## at most yaw_cap angle units (1024 a turn) a tick, towards the unit's facing
## again when the movement is small or over. Shorter movements keep the
## facing (side or back steps, drawn by the shader).
const YAW_WIN := 5
const YAW_CAP := 34              # 120 degrees a second (a tick is 0.1 s)
const YAW_LARGE_D := 614
const YAW_LARGE_P := 8192
const YAW_RING := YAW_WIN + 1

const SETTINGS := "user://settings.cfg"

## Sprite cells (see soldiers.gdshaderinc): local box x -1.6..4.4 m forward,
## y -1.25..1.25 m to the right, ATLAS_PX_PER_M pixels per metre.
const SPRITES := 12
const CELL_X0 := -1.6
const CELL_W := 6.0
const CELL_Y0 := -1.25
const CELL_H := 2.5
const ATLAS_PX_PER_M := 24
## Quad drawn per sprite: xmin, xmax, ymin, ymax (metres). The CPU-fed
## shader has the same table as constants (soldiers.gdshaderinc sprite_rect).
const SPR_RECT: Array[Vector4] = [
	Vector4(-0.6, 0.85, -0.6, 0.6),   # 0 sword and shield
	Vector4(-0.6, 2.35, -0.6, 0.6),   # 1 spear
	Vector4(-0.75, 4.45, -0.6, 0.6),  # 2 pike
	Vector4(-0.6, 0.75, -0.62, 0.62), # 3 bow
	Vector4(-0.6, 1.5, -0.62, 0.62),  # 4 javelins
	Vector4(-1.45, 1.7, -0.62, 0.62), # 5 horse and rider
	Vector4(-0.55, 0.6, -0.55, 0.55), # 6 artillery crew
	Vector4(-1.2, 1.45, -1.05, 1.05), # 7 bolt thrower (engine)
	Vector4(-1.6, 1.75, -1.0, 1.0),   # 8 stone thrower (engine)
	Vector4(-1.55, 1.95, -0.62, 0.62), # 9 camel and rider
	Vector4(-1.6, 2.55, -1.25, 1.25), # 10 war elephant (the big body: a size of its own)
	Vector4(-0.6, 0.65, -0.3, 0.3),   # 11 war dog
]
## Engine view states (both paths; soldiers.gdshaderinc): 6 working (idle /
## on the move), 7 wrecked, 8 abandoned (left on the field: whole), 9-12
## working and shooting, its attack frame 0-3 from its reload (0 loaded, 1
## just shot, 2 / 3 winding): an atlas engine's firing cycle follows the
## sim's shots, not the clock. View only (read from e_reload, never written).
const ENGINE_OK := 6
const ENGINE_OUT := 7
const ENGINE_LEFT := 8
const ENGINE_SHOOT := 9

## Self-check (probe): PROBE_FRAMES frames into a battle (and again after a
## switch of path), only the soldier layers are drawn into a small offscreen
## viewport around the biggest unit and the drawn pixels are counted;
## `probed` reports them with the path ("gpu" texture or "cpu" fed;
## telemetry, console "SOLDIER_PROBE", server/cmd/webcheck). Zero pixels
## with men alive means this device draws no soldiers on that path.
signal probed(drawn: int, men: int, path: String)
const PROBE_LAYER := 1 << 19   # visibility layer only the probe viewport draws
const PROBE_PX := 128          # probe viewport size (px), 2 px a metre
const PROBE_FRAMES := 30

## Built once per page session (procedural, ~30k pixels).
static var _atlas_cache: ImageTexture = null
## Faction palettes as a texture (one row each: primary, secondary, accent,
## pattern colour with pattern_k in alpha), read in the fragment stage.
static var _pal_cache: ImageTexture = null
## Side palettes when nothing names a unit's faction (scenarios, custom
## battles without faction-only units): Rome and Carthage.
const DEFAULT_SIDE_FACTION: Array[String] = ["rome", "carthage"]

var px_per_m: float = 10.0
var sim  # BattleSim (untyped to keep the view decoupled)
## Units drawn highlighted (selection).
var selected_units: Dictionary = {}
## The side whose view this is: the men of a unit hidden from it (the
## enemy's assassin before he acts, BattleSim.hidden_from) are not drawn.
var viewer_side := -1
## The interpolation of the frame (0 = the previous tick, 1 = this one; set_alpha): the trays and standards follow it.
var alpha := 1.0
## Tabletop pass 1: Graphics Low draws the bases as plain dark ellipses (set before setup).
var base_low := false
## Bodies lie where they fell for the whole battle (2026-11-06, replacing tabletop pass 1's 60 s fade and 40 a unit): a man the
## sim lists dead keeps his last frame and base at his death point, at most CAS_TOTAL on the field; past that the oldest sink
## into the ground over CAS_SINK ticks (10 s) and are sent off the field. View only: the sim keeps its dead.
const CAS_TOTAL := 4000
const CAS_SINK := 100
var cas_cap := CAS_TOTAL                # (a test lowers it)
## Campaign faction index per unit (CBattle "unit_faction", sim unit order;
## set before setup; -1 or missing: from its side, see _palette_rows).
var unit_faction: Array = []
## Atlas animation (anim_on): off holds every atlas man on his first frame.
var animate := true
## The path in use: false = texture, true = CPU-fed (see set_cpu_fed).
var cpu_fed := false
## Switch to the CPU-fed path (and remember it) when the probe sees no
## soldiers drawn; off when --soldiers= forces a path.
var auto_fallback := true

var _layers: Array[MultiMeshInstance2D] = []
var _base_layer: MultiMeshInstance2D
var _pr_layer: MultiMeshInstance2D
var _materials: Array[ShaderMaterial] = []   # the soldier materials in use
var _pr_mat: ShaderMaterial                  # the missile material in use
var _atlas: ImageTexture
var _aabb: AABB
var _n_inst := 0
var _pr_cap := 0
var _flags := PackedInt32Array()
var _unit_sprite := PackedInt32Array()
var _unit_engine := PackedInt32Array()  # engine sprite per unit (0 = none)
var _unit_look := PackedInt32Array()    # sprite set + 64 x palette row per unit
var _unit_elook := PackedInt32Array()   # engine set + 64 x palette row per unit (its engines)
var _pal_rows := PackedInt32Array()
var _e_state := PackedInt32Array()
var _pr_flags := PackedInt32Array()
var _blocks := BLOCKS                     # texture blocks (+1 in the true view: the order)
var _pr_was_active := true
var _probe_frames := 0
var _probe_fail := false

# Texture path (built on first use).
var _gpu_built := false
var _mm: MultiMesh
var _gpu_mats: Array[ShaderMaterial] = []
var _image: Image
var _tex: ImageTexture
var _rows: int = 1
var _pr_mm: MultiMesh
var _pr_gpu_mat: ShaderMaterial
var _pr_image: Image
var _pr_tex: ImageTexture
var _pr_rows: int = 1

# CPU-fed path (built on first use): the MultiMesh buffers as images
# (FORMAT_RF, STRIDE floats wide, one row per instance) that whole columns
# are blitted into, and a one-column scratch image.
var _cpu_built := false
var _mm_cpu: MultiMesh
var _cpu_mats: Array[ShaderMaterial] = []
var _cbuf: Image
var _ccol: Image
var _runs := PackedInt32Array()   # [first instance, count, unit] per run of one unit
var _last_eu := PackedInt32Array()  # sim.e_unit at the last upload (engines left / taken up)
var _pr_mm_cpu: MultiMesh
var _pr_cpu_mat: ShaderMaterial
var _pr_cbuf: Image
var _pr_ccol: Image
var _pr_n := 0                            # missile slots in the MultiMesh
var _pr_code := PackedFloat32Array()
var _pr_unit_seen := PackedInt32Array()
var _pr_ak_seen := PackedInt32Array()
var _ak_fire := {}                        # ammunition rows that set fire
var _pr_t0_seen := PackedInt32Array()
var _pr_t1_seen := PackedInt32Array()
var _pr_free_tail := PackedInt32Array()   # cap x -1 (t1 of free slots)
# Missile heights (view only): per slot, the height above the ground at the firing point and at the landing point in dm (a wall
# walk, as the men on it are drawn), worked out once when the slot's t0 changes.
var _pr_hs := PackedInt32Array()
var _pr_he := PackedInt32Array()
var _pr_hpack := PackedInt32Array()       # hs + 1024 x he (the texture path's block 9)
var _pr_h_t0 := PackedInt32Array()
var _pr_hi := 0                           # one past the highest slot used so far
# The oblique view.
var _unit_ext := PackedInt32Array()       # per unit: its wall walk's height (dm), 0 on the ground
var _flights: Array = []                  # the stone walls' stair runs (CityDraw.stair_flights), per segment end
var _man_ext := PackedInt32Array()        # per man: his height on a stair's flight (dm; texture block 10), else 0
var _man_ext_on := PackedInt32Array()     # the men given one at the last upload (cleared at the next)
var _ord_idx: Image                       # (texture path) 2 x n RGBA8: the instance index (column 0) for the sort keys
var _ord_img: Image
var _cbuf2: Image                         # (CPU path) the reordered buffer
var order_us := 0                         # microseconds the last ordering took (benchmarks)
## The 3D view (game/view3d.gd): its MultiMeshes (TRANSFORM_3D, no custom data) take the CPU-fed buffers as they are, 12 floats
## an instance (the men unordered: depth sorts them); the 2D layers are not drawn. Set by the view before the first upload.
var v3d_mm: MultiMesh = null
var figs: Node3D = null   # the men drawn as 3D figures (game/figures3d.gd, `--soldiers=model`), or null: the cards
var v3d_pr_mm: MultiMesh = null
var _occ_tex: Texture2D = null            # the kit's nearness (game/kit_occluder.gd), or null
var _occ_near := Vector2(0.0, 1.0)
## Microseconds the last upload() took (both paths; for benchmarks).
var upload_us := 0
## The yaw-rate cap in angle units a tick (tests set it; YAW_CAP).
var yaw_cap := YAW_CAP
## Large movement turns men to their heading (false: always the sim's facing).
var follow_heading := true

# Drawn heading state, per soldier / unit (see _update_yaw).
var _yc := PackedInt32Array()       # soldier: drawn yaw 0..1023 while overridden, else -1
var _yd := PackedInt32Array()       # soldier: its change since the last tick
var _yu_seen := PackedInt32Array()  # unit: facing at the last update
var _yu_ovr := PackedInt32Array()   # unit: men overridden at the last update
var _ring_x: Array[PackedInt32Array] = []
var _ring_y: Array[PackedInt32Array] = []
var _yaw_tick := -1
var _yaw_sim = null
var _yaw_out := PackedInt32Array()  # the state words of the last update (same tick: reused)
var _yaw_users := 0                 # men overridden at the last update


func setup(p_sim, p_px_per_m: float) -> void:
	sim = p_sim
	px_per_m = p_px_per_m
	SpriteOb.ensure()
	_blocks = BLOCKS + 2
	_n_inst = sim.n + sim.n_eng
	_unit_ext.resize(sim.n_units)
	_unit_ext.fill(0)
	_man_ext.resize(_n_inst)
	_man_ext.fill(0)
	var lay: Dictionary = sim.map_info.get("city", {}) if sim.map_info is Dictionary else {}
	if int(lay.get("palisade", 0)) == 0 and not "--kit-palisade" in OS.get_cmdline_user_args():
		# (A stockade's men keep the walk's height on its stairs: its plank stairs run along the wall, not on the run.)
		_flights = CityDraw.stair_flights(lay)
	_pr_cap = sim.pr_t1.size()
	_pr_hs.resize(_pr_cap)
	_pr_he.resize(_pr_cap)
	_pr_hpack.resize(_pr_cap)
	_pr_h_t0.resize(_pr_cap)
	_pr_h_t0.fill(-2)
	for k in UT.AMMO.size():
		if UT.ammo_stat(k, "fire") > 0:
			_ak_fire[k] = true
	_flags.resize(sim.n_units)
	_unit_sprite.resize(sim.n_units)
	_unit_engine.resize(sim.n_units)
	_unit_look.resize(sim.n_units)
	_unit_elook.resize(sim.n_units)
	_e_state.resize(sim.n_eng)
	_pr_flags.resize(sim.n_units)
	var pal := _palette_rows()
	_pal_rows = pal
	for u in sim.n_units:
		_unit_sprite[u] = UT.stat(sim.u_otype[u], "sprite")
		_unit_look[u] = UT.stat(sim.u_otype[u], "sprite_set") + 64 * pal[u]
		_unit_engine[u] = _engine_sprite_of(u)
		_unit_elook[u] = _engine_set_of(u) + 64 * pal[u]
		_pr_flags[u] = _pr_flag_of(u)
	_last_eu = sim.e_unit.duplicate()

	var fw: float = sim.field_w / 1024.0 * px_per_m
	var fh: float = sim.field_h / 1024.0 * px_per_m
	var pad := px_per_m * 6.0
	# The shaders place everything, so give the MultiMeshes bounds covering
	# the whole field to avoid culling.
	_aabb = AABB(Vector3(-pad, -pad, -1.0), Vector3(fw + 2.0 * pad, fh + 2.0 * pad, 2.0))
	# (On the board: lifted by the hills and the walls, the figures standing up from their feet.)
	var up := BoardView.lift_max + px_per_m * 40.0
	_aabb = AABB(Vector3(-pad, -pad - up, -1.0), Vector3(fw + 2.0 * pad, fh + 2.0 * pad + up, 2.0))
	_atlas = _make_atlas()
	_base_layer = MultiMeshInstance2D.new()   # the figure bases, under the corpses and the living
	add_child(_base_layer)
	for pass_id in 2:
		var mmi := MultiMeshInstance2D.new()
		mmi.texture = _atlas
		add_child(mmi)
		_layers.append(mmi)
	_cas_init()
	_pr_layer = MultiMeshInstance2D.new()
	add_child(_pr_layer)

	auto_fallback = false
	_probe_frames = -1   # (the 3D view draws the men itself from the CPU-fed buffer; the 2D probe would see nothing)
	# Testing aid: the texture path's probe reports nothing drawn, as on the
	# devices it fails on (exercises the automatic switch).
	_probe_fail = "--soldier-probe-fail" in _launch_args() or "--soldier-probe-fail=1" in _launch_args()
	# Testing aid: hold the atlas men's animation (frame-time comparisons).
	if "--soldier-anim=0" in _launch_args():
		animate = false
	set_cpu_fed(true)


## Use the CPU-fed path (true) or the texture path (false) from now on.
func set_cpu_fed(on: bool) -> void:
	cpu_fed = on
	if on:
		_build_cpu()
	else:
		_build_gpu()
	_materials = _cpu_mats if on else _gpu_mats
	for k in 2:
		_layers[k].multimesh = _mm_cpu if on else _mm
		_layers[k].material = _materials[k]
	_base_layer.multimesh = _mm_cpu if on else _mm
	_base_layer.material = _materials[2]
	_pr_layer.multimesh = _pr_mm_cpu if on else _pr_mm
	_pr_mat = _pr_cpu_mat if on else _pr_gpu_mat
	_pr_layer.material = _pr_mat
	_pr_was_active = true
	_pr_t0_seen = PackedInt32Array()  # upload the missiles again
	if sim != null:
		upload()
		set_alpha(1.0)


func _soldier_material(shader: Shader, pass_id: int) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("px_per_unit", px_per_m / 1024.0)
	mat.set_shader_parameter("layer_pass", pass_id)
	mat.set_shader_parameter("atlas_shade", load(ATLAS_SHADE_PATH) as Texture2D)
	mat.set_shader_parameter("atlas_mask", load(ATLAS_MASK_PATH) as Texture2D)
	mat.set_shader_parameter("pal_tex", palette_texture())
	mat.set_shader_parameter("anim_on", 1.0 if animate else 0.0)
	_ob_params(mat, true)
	return mat


## The oblique view's uniforms (the board, the sheets, the kit's nearness) on a soldier, base or missile material.
func _ob_params(mat: ShaderMaterial, figures: bool) -> void:
	BoardView.apply(mat)
	if figures and SpriteOb.source != "":
		SpriteOb.apply_sheets(mat)
		mat.set_shader_parameter("ob_tab", SpriteOb.tab)
		mat.set_shader_parameter("ob_cell", SpriteOb.cells)
		mat.set_shader_parameter("ob_k", px_per_m / SpriteOb.ppm)
		mat.set_shader_parameter("ob_maxf", float(SpriteOb.max_frames))
	elif figures:
		var none := PackedVector4Array()
		none.resize(64)
		mat.set_shader_parameter("ob_cell", none)
	mat.set_shader_parameter("ob_occ_on", 1.0 if _occ_tex != null else 0.0)
	if _occ_tex != null:
		mat.set_shader_parameter("ob_occ", _occ_tex)
		mat.set_shader_parameter("ob_near_r", _occ_near)


## The faction colour of unit u (its palette's primary: the men's main colour, the standard's pennant).
func pal_color(u: int) -> Color:
	var r: int = _pal_rows[u] if u < _pal_rows.size() else 0
	return SpriteAtlas.PALETTES[clampi(r, 0, SpriteAtlas.PALETTES.size() - 1)][0]


func _base_material(shader: Shader) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("px_per_unit", px_per_m / 1024.0)
	mat.set_shader_parameter("pal_tex", palette_texture())
	mat.set_shader_parameter("low", 1.0 if base_low else 0.0)
	_ob_params(mat, false)
	return mat


## Graphics Low (or back): the bases as plain dark ellipses.
func set_base_low(on: bool) -> void:
	base_low = on
	for m in _gpu_mats + _cpu_mats:
		if m.shader == BASE_SHADER or m.shader == BASE_SHADER_CPU or m.shader == BASE_SHADER_OB or m.shader == BASE_SHADER_OB_CPU:
			m.set_shader_parameter("low", 1.0 if on else 0.0)


## Hold (false) or run the atlas men's animation (Graphics Low may hold it).
func set_animate(on: bool) -> void:
	animate = on
	for m in _gpu_mats + _cpu_mats:
		m.set_shader_parameter("anim_on", 1.0 if on else 0.0)


static func palette_texture() -> ImageTexture:
	if _pal_cache != null:
		return _pal_cache
	var n := SpriteAtlas.PALETTES.size()
	var img := Image.create(4, n, false, Image.FORMAT_RGBA8)
	for r in n:
		var p: Array = SpriteAtlas.PALETTES[r]
		for c in 4:
			var col: Color = p[c]
			if c == 3:
				col.a = 1.0 if int(p[4]) != 0 else 0.0
			img.set_pixel(c, r, col)
	_pal_cache = ImageTexture.create_from_image(img)
	return _pal_cache


## Palette row (SpriteAtlas.PALETTE_KEYS) of campaign faction f: its own key
## if it has a palette; else the FACTIONS row's view-only "palette" key; else
## a fixed fallback by faction index (other packs' factions).
static func palette_row_of(f: int) -> int:
	var fd: Dictionary = CData.FACTIONS[f]
	var r := SpriteAtlas.PALETTE_KEYS.find(str(fd["key"]))
	if r < 0 and fd.has("palette"):
		r = SpriteAtlas.PALETTE_KEYS.find(str(fd["palette"]))
	if r < 0:
		r = f % SpriteAtlas.PALETTE_KEYS.size()
	return r


## Palette row (SpriteAtlas.PALETTE_KEYS) per unit: its campaign faction's
## (unit_faction); else its side's: the faction most of the side's known
## units belong to, else the faction whose roster alone has the side's
## units (custom battles: principes say Rome), else Rome / Carthage.
func _palette_rows() -> PackedInt32Array:
	var nu: int = sim.n_units
	var rows := PackedInt32Array()
	rows.resize(nu)
	rows.fill(-1)
	var votes := [{}, {}]
	for u in nu:
		var f := int(unit_faction[u]) if u < unit_faction.size() else -1
		if f >= 0 and f < CData.FACTIONS.size():
			rows[u] = palette_row_of(f)
			if rows[u] >= 0:
				var sd: Dictionary = votes[sim.u_side[u] & 1]
				sd[rows[u]] = int(sd.get(rows[u], 0)) + 2
	# Faction-only units (a key in one roster alone) vote a little.
	for u in nu:
		if rows[u] >= 0:
			continue
		var key := UT.key_of(sim.u_otype[u])
		var only := ""
		for fk in CData.ROSTERS:
			var has := false
			for line in CData.ROSTERS[fk]:
				if (CData.ROSTERS[fk][line] as Array).has(key):
					has = true
			if has:
				only = str(fk) if only == "" else "-"
		if only != "" and only != "-":
			var r := SpriteAtlas.PALETTE_KEYS.find(only)
			if r >= 0:
				var sd: Dictionary = votes[sim.u_side[u] & 1]
				sd[r] = int(sd.get(r, 0)) + 1
	var side_row := PackedInt32Array([SpriteAtlas.PALETTE_KEYS.find(DEFAULT_SIDE_FACTION[0]),
		SpriteAtlas.PALETTE_KEYS.find(DEFAULT_SIDE_FACTION[1])])
	for sd in 2:
		var best := -1
		for r in SpriteAtlas.PALETTE_KEYS.size():  # (index order: ties go to the first)
			if int(votes[sd].get(r, 0)) > int(votes[sd].get(best, 0)):
				best = r
		if best >= 0:
			side_row[sd] = best
	for u in nu:
		if rows[u] < 0:
			rows[u] = maxi(side_row[sim.u_side[u] & 1], 0)
	return rows


func _missile_material(shader: Shader) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("px_per_unit", px_per_m / 1024.0)
	var mask := 0
	for k in UT.AMMO.size():
		if UT.ammo_stat(k, "fire") > 0:
			mask += 1 << k
	mat.set_shader_parameter("fire_mask", float(mask))
	_ob_params(mat, false)
	return mat


func _build_gpu() -> void:
	if _gpu_built:
		return
	_gpu_built = true
	_rows = maxi(1, (maxi(_n_inst, sim.n_units) + TEX_W - 1) / TEX_W)
	var bytes := PackedByteArray()
	bytes.resize(_blocks * _rows * TEX_W * 4)
	_image = Image.create_from_data(TEX_W, _blocks * _rows, false, Image.FORMAT_RGBA8, bytes)
	_tex = ImageTexture.create_from_image(_image)
	_mm = _index_multimesh(_n_inst)
	var rects: Array = []
	for r in SPR_RECT:
		rects.append(r)
	for pass_id in 2:
		var mat := _soldier_material(SHADER_OB, pass_id)
		mat.set_shader_parameter("data_tex", _tex)
		mat.set_shader_parameter("rows_per_block", _rows)
		mat.set_shader_parameter("tex_width", TEX_W)
		mat.set_shader_parameter("spr_rect", rects)
		mat.set_shader_parameter("frame_tab", SpriteAtlas.TABLE)
		_gpu_mats.append(mat)
	_gpu_mats.append(_base_material(BASE_SHADER_OB))
	_gpu_mats[2].set_shader_parameter("data_tex", _tex)
	_gpu_mats[2].set_shader_parameter("rows_per_block", _rows)
	_gpu_mats[2].set_shader_parameter("tex_width", TEX_W)
	# Projectiles: one instance per sim projectile slot.
	_pr_rows = maxi(1, (maxi(_pr_cap, sim.n_units) + TEX_W - 1) / TEX_W)
	var pbytes := PackedByteArray()
	pbytes.resize(PR_BLOCKS * _pr_rows * TEX_W * 4)
	_pr_image = Image.create_from_data(TEX_W, PR_BLOCKS * _pr_rows, false, Image.FORMAT_RGBA8, pbytes)
	_pr_tex = ImageTexture.create_from_image(_pr_image)
	_pr_mm = _index_multimesh(_pr_cap)
	_pr_gpu_mat = _missile_material(PR_SHADER_OB)
	_pr_gpu_mat.set_shader_parameter("data_tex", _pr_tex)
	_pr_gpu_mat.set_shader_parameter("rows_per_block", _pr_rows)
	_pr_gpu_mat.set_shader_parameter("tex_width", TEX_W)


## A MultiMesh of `count` unit quads at identity carrying their index in
## INSTANCE_CUSTOM (texture path).
func _index_multimesh(count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = _make_quad()
	mm.instance_count = count
	for i in count:
		mm.set_instance_transform_2d(i, Transform2D.IDENTITY)
		mm.set_instance_custom_data(i, _index_data(i))
	mm.custom_aabb = _aabb
	return mm


func _build_cpu() -> void:
	if _cpu_built:
		return
	_cpu_built = true
	_mm_cpu = _cpu_multimesh(_n_inst)
	_cbuf = Image.create(STRIDE, maxi(_n_inst, 1), false, Image.FORMAT_RF)
	_cbuf2 = Image.create(STRIDE, maxi(_n_inst, 1), false, Image.FORMAT_RF)
	_ccol = Image.create(1, maxi(_n_inst, 1), false, Image.FORMAT_RF)
	var idx := PackedFloat32Array()
	idx.resize(_n_inst)
	for i in _n_inst:
		idx[i] = float(i)
	if _n_inst > 0:
		_ccol.set_data(1, _n_inst, false, Image.FORMAT_RF, idx.to_byte_array())
		_cbuf.blit_rect(_ccol, Rect2i(0, 0, 1, _n_inst), Vector2i(C_IDX, 0))
	_build_runs()
	for pass_id in 2:
		_cpu_mats.append(_soldier_material(SHADER_OB_CPU, pass_id))
	_cpu_mats.append(_base_material(BASE_SHADER_OB_CPU))
	_pr_mm_cpu = _cpu_multimesh(0)
	_pr_n = 0
	_pr_free_tail.resize(_pr_cap)
	_pr_free_tail.fill(-1)
	_pr_cpu_mat = _missile_material(PR_SHADER_OB_CPU)


## Runs of consecutive instances of one unit (soldiers, then engines): the
## per-unit columns are filled a run at a time; the sprite column too.
## unit_of never changes; e_unit and the engine sprites change when engines
## are left or taken up (_refresh_engines rebuilds the runs then).
func _build_runs() -> void:
	_runs.clear()
	var units: PackedInt32Array = sim.unit_of + sim.e_unit
	var i := 0
	while i < _n_inst:
		var j := i + 1
		while j < _n_inst and j != sim.n and units[j] == units[i]:
			j += 1
		_runs.append_array(PackedInt32Array([i, j - i, units[i]]))
		i = j
	# Sprites: soldiers their unit's own, engines the engine's.
	for r in range(0, _runs.size(), 3):
		var u := _runs[r + 2]
		var spr := _unit_sprite[u] if _runs[r] < sim.n else _unit_engine[u]
		_cbuf.fill_rect(Rect2i(C_SPRITE, _runs[r], 1, _runs[r + 1]), Color(float(spr), 0.0, 0.0))
		var look := _unit_look[u] if _runs[r] < sim.n else _unit_elook[u]
		_cbuf.fill_rect(Rect2i(C_LOOK, _runs[r], 1, _runs[r + 1]), Color(float(look), 0.0, 0.0))
	_side_reapply()


## Engine sprite of the engines whose e_unit is u: those it works (its
## current type), else, for a battery, its own engines (left on the field,
## they keep pointing at it); 0 none.
func _engine_sprite_of(u: int) -> int:
	var ty: int = sim.u_type[u] if UT.cls(sim.u_type[u]) == UT.CLS_ART else sim.u_otype[u]
	var kind := UT.stat(ty, "m_kind") if UT.cls(ty) == UT.CLS_ART else 0
	return 7 if kind == 1 else (8 if kind == 2 else 0)


## Atlas engine set of the engines whose e_unit is u (as _engine_sprite_of;
## 0: the procedural engine sprite).
func _engine_set_of(u: int) -> int:
	var ty: int = sim.u_type[u] if UT.cls(sim.u_type[u]) == UT.CLS_ART else sim.u_otype[u]
	return UT.stat(ty, "engine_set") if UT.cls(ty) == UT.CLS_ART else 0


## Missile look of unit u's shots: bit 0 side, bits 1-2: 0 arrow, 1
## javelin, 2 bolt, 3 stone, 4 sling bullet, 5 gunpowder small arms' ball, 6 a gun's round shot (direct fire at 200 m/s or more; what
## it shoots now: its own missiles or the engines it works).
func _pr_flag_of(u: int) -> int:
	var ty: int = sim.u_type[u]
	var mk := 0 if UT.stat(ty, "m_arc") != 0 or UT.stat(ty, "m_ak") == UT.ammo_index("arrows") else 1  # (flat bolt-arrows: arrows)
	if UT.cls(ty) == UT.CLS_ART:
		mk = 2 if UT.stat(ty, "m_kind") == 1 else 3
		if mk == 2 and UT.stat(ty, "m_speed") >= 10240:
			mk = 6  # a gun's round shot (the bolt engines fly at 20 to 22 m/s and keep the bolt)
	elif UT.stat(ty, "m_ak") >= 0 and UT.stat(ty, "m_ak") == UT.ammo_index("sling"):
		mk = 4  # sling stones and lead bullets: small bullets
	elif UT.stat(ty, "m_speed") >= 10240:
		mk = 5  # gunpowder small arms (muskets, pistols, arquebuses: 200 m/s; guns are CLS_ART above): a ball and its streak
	return (sim.u_side[u] & 1) | (mk << 1)


## Engines left or taken up since the last upload: the engine sprites and
## missile looks per unit follow, and the CPU path's runs are rebuilt.
func _refresh_engines() -> void:
	var changed := false
	for u in sim.n_units:
		var k := _engine_sprite_of(u)
		if k != _unit_engine[u]:
			_unit_engine[u] = k
			changed = true
		var el := _engine_set_of(u) + 64 * _pal_rows[u]
		if el != _unit_elook[u]:
			_unit_elook[u] = el
			changed = true
		_pr_flags[u] = _pr_flag_of(u)
	if sim.e_unit != _last_eu:
		_last_eu = sim.e_unit.duplicate()
		changed = true
	if changed and _cpu_built:
		_build_runs()
		if figs != null:
			figs.engines_changed()   # (the 3D figures of the guns: their runs and instance counts again, game/figures3d.gd)


func _cpu_multimesh(count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = _make_quad()
	mm.instance_count = count
	mm.custom_aabb = _aabb
	return mm


func _process(_delta: float) -> void:
	if _probe_frames < 0 or sim == null:
		return
	_probe_frames += 1
	if _probe_frames >= PROBE_FRAMES:
		_probe_frames = -1
		if DisplayServer.get_name() != "headless":
			_probe()


func _probe() -> void:
	# The biggest unit on the field, framed at 2 px a metre.
	var best := -1
	for u in sim.n_units:
		if sim.u_alive[u] > 0 and (best < 0 or sim.u_alive[u] > sim.u_alive[best]):
			best = u
	if best < 0:
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(PROBE_PX, PROBE_PX)
	vp.transparent_bg = true
	vp.world_2d = get_viewport().world_2d
	vp.canvas_cull_mask = PROBE_LAYER
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	# The soldier layers and every canvas item above them carry the probe's
	# layer (a hidden parent hides its children in a viewport too); nothing
	# else does, so the probe sees soldiers on a transparent background.
	var n: Node = self
	while n is CanvasItem:
		(n as CanvasItem).visibility_layer |= PROBE_LAYER
		n = n.get_parent()
	for mmi in _layers:
		mmi.visibility_layer |= PROBE_LAYER
	add_child(vp)
	var k := 2.0 / px_per_m
	var c := BoardView.to_board(Vector2(sim.u_cx[best], sim.u_cy[best]) / 1024.0 * px_per_m)
	vp.canvas_transform = Transform2D(0.0, Vector2(k, k), 0.0, Vector2(PROBE_PX, PROBE_PX) * 0.5 - c * k)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var drawn := 0
	var img := vp.get_texture().get_image()
	if img != null:
		img.convert(Image.FORMAT_RGBA8)
		var px := img.get_data()
		for i in range(3, px.size(), 4):
			if px[i] > 64:
				drawn += 1
	vp.queue_free()
	if _probe_fail and not cpu_fed:
		drawn = 0
	var men := int(sim.u_alive[best])
	probed.emit(drawn, men, "cpu" if cpu_fed else "gpu")
	if drawn == 0 and men > 0 and not cpu_fed and auto_fallback:
		# This device draws nothing from the texture path: switch now, for
		# later battles too, and check the fallback the same way.
		set_cpu_fed(true)
		save_pref("cpu")
		_probe_frames = 0


## The animation pilot's going-down frames (3D view, art_pipeline.md "The animation pilot"): + CROUCH_AGE x the ticks since the
## unit's suppression rose from none, to 4 (the shader plays crouch frames 0-1 over the first ticks, then holds 2-3). View only.
const CROUCH_AGE := 256
const F_RUN := 2048     # the animation set's gallop: the unit runs or charges (3D view, animation set on)
var _cr_t := PackedInt32Array()    # per unit: the tick its suppression rose, -1 none
var _cr_tick := -1
var _cr_t0 := -1                   # the tick of the first look (suppression already there is not a fresh rise)


func _run_flag(u: int) -> int:
	if SpriteOb.anim and (sim.u_run[u] != 0 or sim.u_charge[u] != 0):
		return F_RUN
	return 0


func _crouch_age(u: int, supp: int, tick: int) -> int:
	if not SpriteOb.anim:
		return 0
	if _cr_t.size() != sim.n_units or tick < _cr_tick:
		_cr_t.resize(sim.n_units)
		_cr_t.fill(-1)
		_cr_t0 = tick
	_cr_tick = tick
	if supp == 0:
		_cr_t[u] = -1
		return 0
	if _cr_t[u] < 0:
		_cr_t[u] = tick - 100 if tick == _cr_t0 else tick   # (suppressed at the first look: already down)
	return CROUCH_AGE * mini(tick - _cr_t[u], 4)


## Men at a low wall kneel while they reload (docs/design/battle_sim.md "Men at a low wall kneel while they reload"). View only: reads the
## sim, writes nothing to it. `kneel_at(sim, u, m, t)`: 0 or the man's kneel code at tick t, when ALL hold: his unit stands at cover spots
## (u_cvb >= 0), fires man by man (_pm_on: the s_rl rule), is ready, not on the move, nobody on it hand to hand, shows no suppression
## crouch; its shot is a firearm or a crossbow; he is alive (formed) and within KNEEL_AT of his slot's place; his slot is at a low wall
## (sl_cvk 0 and a covering cell of CS_H up to CS_LOW lies within 1.5 m of the place toward u_cvb); r >= 30 reload ticks and
## s + KNEEL_DOWN <= t < s + r - KNEEL_UP (s: the tick of his last shot, r: _pm_unit's reload). Code: 1 to 5 going down, 1 + the ticks since
## he went down (5: held), 6 and 7 the last 3 ticks, the rise (frame 1, then frame 0). The layer packs it into C_IDX (the man's index +
## KN_IDX x code) for the 3D shaders, only for the men of cover units and only on the CPU-fed buffer with the animation set on.
const FM := preload("res://sim/fixed_math.gd")
const KNEEL_DOWN := 5    # ticks after his shot before he goes down (his fire frames and smoke show first)
const KNEEL_UP := 8      # ticks he stands before he is loaded again (he is up, presents and fires on time)
const KNEEL_MIN_R := 30  # a reload shorter than this never kneels
const KNEEL_AT := 614    # within 0.6 m of his slot's place
const KN_IDX := 262144   # C_IDX: index + KN_IDX x code (a battle has fewer men than that; the code stays exact in a float32 to 2^24)
static var kneel_on := true
static var kn_wall_tests := 0       # statistics: the wall test computed (per slot place, kept until the place or the bearing changes)
static var kn_calls := 0
static var _kn_sim_id := 0
static var _kn_key := PackedInt64Array()   # per slot (u_slot_base + slot): the place and bearing its wall result is for
static var _kn_val := PackedByteArray()    # ... and the result (1 a low wall before it, 0 none)
static var _kn_ut := PackedInt32Array()    # per unit: the tick its reload below was worked out at
static var _kn_ur := PackedInt32Array()    # ... the reload (0: the unit does not kneel at that tick)


## The unit's reload in ticks for the kneel, 0 when the unit's men do not kneel at tick t (points 1 and 2).
static func _kn_unit(bs, u: int, t: int) -> int:
	if _kn_ut.size() != bs.n_units or _kn_sim_id != bs.get_instance_id():
		_kn_sim_id = bs.get_instance_id()
		_kn_ut.resize(bs.n_units)
		_kn_ut.fill(-1)
		_kn_ur.resize(bs.n_units)
		_kn_ur.fill(0)
		_kn_key.resize(bs.slot_soldier.size())
		_kn_key.fill(-1)
		_kn_val.resize(bs.slot_soldier.size())
		_kn_val.fill(0)
	if _kn_ut[u] == t:
		return _kn_ur[u]
	_kn_ut[u] = t
	_kn_ur[u] = 0
	var ty: int = bs.u_type[u]
	if bs.u_cvb[u] < 0 or bs.u_state[u] != bs.U_READY or bs.u_cls[u] != UT.CLS_MISSILE or bs.supp_state(u) != 0:
		return 0
	if bs.ft_on == 0 or not bs._pm_on(u) or bs.u_contact[u] != 0 or bs.u_fighting[u] != 0:
		return 0
	if bs.t_m_gun[ty] == 0 and bs.t_m_ak[ty] != 2:
		return 0   # (a firearm or a crossbow: bows, javelins and slings never kneel to reload)
	var still: int = bs._bnd_still(u) if bs.u_bnd[u] != 0 else -1
	if bs.u_moved[u] != 0 and still < 0:
		return 0
	var ks: int = bs.u_sk[u]
	var kstd: int = bs.t_m_ak[ty]
	var pref: bool = ks >= 0 and bs.u_akind[u] != 0
	var r: int = bs.t_m_reload[ty] * bs.t_k_rate[ks if pref else kstd] / 100 if kstd >= 0 else bs.t_m_reload[ty]
	r = bs._vet_rl(u, r)
	if bs.sup_on != 0 and bs.u_sus[u] != bs.SUP_NONE:
		r = r * 100 / bs._supp_fire(u)
	_kn_ur[u] = r if r >= KNEEL_MIN_R else 0
	return _kn_ur[u]


## Point 4: a low covering cell (CS_H up to CS_LOW) within 1.5 m of the place toward the bearing; the slot's spot is no tall cover's.
static func _kn_wall(bs, g: int, px: int, py: int, b: int) -> bool:
	var key: int = (px << 40) | (py << 12) | b
	if _kn_key[g] == key:
		return _kn_val[g] != 0
	kn_wall_tests += 1
	var low := false
	if bs.sl_cvk[g] == 0:
		var fc: int = FM.cos_a(b)
		var fs: int = FM.sin_a(b)
		for d in [1024, 1536]:
			var cx: int = px + fc * d / FM.TRIG_ONE
			var cy: int = py + fs * d / FM.TRIG_ONE
			if cx < 0 or cy < 0 or (cx >> 11) >= bs.ob_w or (cy >> 11) >= bs.ob_h:
				continue
			var c: int = (cy >> 11) * bs.ob_w + (cx >> 11)
			var k: int = bs.obs[c]
			if k == MapGen.C_OPEN:
				continue
			var top: int = bs._cell_top(c, k)
			if top >= bs.CS_H and top < bs.CS_LOW:
				low = true
				break
	_kn_key[g] = key
	_kn_val[g] = 1 if low else 0
	return low


static func kneel_at(bs, u: int, m: int, t: int) -> int:
	kn_calls += 1
	if not kneel_on:
		return 0
	var r := _kn_unit(bs, u, t)
	if r == 0:
		return 0
	var s: int = bs.s_rl[m]
	if t < s + KNEEL_DOWN or t >= s + r - KNEEL_UP:
		return 0
	if bs.state[m] != bs.S_FORMED or bs.unit_of[m] != u:
		return 0
	var g: int = bs.u_slot_base[u] + bs.slot_of[m]
	var px: int = bs.u_ax[u] + bs.off_x[g]
	var py: int = bs.u_ay[u] + bs.off_y[g]
	var dx: int = bs.pos_x[m] - px
	var dy: int = bs.pos_y[m] - py
	if dx * dx + dy * dy > KNEEL_AT * KNEEL_AT:
		return 0
	if not _kn_wall(bs, g, px, py, bs.u_cvb[u]):
		return 0
	var rem: int = s + r - KNEEL_UP - t
	if rem <= 1:
		return 7
	if rem <= 3:
		return 6
	return 1 + mini(t - s - KNEEL_DOWN, 4)


var _kn_code := PackedByteArray()      # per man: the code packed into his C_IDX now
var _kn_live := PackedInt32Array()     # the men with a code now
var _kn_stamp := PackedInt32Array()
var _kn_pass := 0


## Writes the kneel codes into the CPU buffer's index column (the men of cover units only; men whose code ended get their index back).
func _kneel_pack() -> void:
	if _kn_code.size() != sim.n:
		_kn_code.resize(sim.n)
		_kn_code.fill(0)
		_kn_stamp.resize(sim.n)
		_kn_stamp.fill(0)
		_kn_live.clear()
	var on: bool = kneel_on and SpriteOb.anim and sim.n < KN_IDX
	if not on and _kn_live.is_empty():
		return
	_kn_pass += 1
	var tick: int = sim.tick
	var fresh := PackedInt32Array()
	if on:
		for u in sim.n_units:
			if sim.u_cvb[u] < 0:
				continue
			var base: int = sim.u_slot_base[u]
			for s in sim.u_alive[u]:
				var i: int = sim.slot_soldier[base + s]
				var c := kneel_at(sim, u, i, tick)
				if c == 0:
					continue
				_kn_stamp[i] = _kn_pass
				fresh.append(i)
				if c != _kn_code[i]:
					_kn_code[i] = c
					_cbuf.set_pixel(C_IDX, i, Color(float(i + KN_IDX * c), 0.0, 0.0))
	for i in _kn_live:
		if _kn_stamp[i] != _kn_pass:
			_kn_code[i] = 0
			_cbuf.set_pixel(C_IDX, i, Color(float(i), 0.0, 0.0))
	_kn_live = fresh


const DuelView := preload("res://game/duel_view.gd")
var _duel := DuelView.new()  # men fight on the sim's beat (3D view, the animation set on, SpriteOb.duel)
const SideView := preload("res://game/side_view.gd")
var _side := SideView.new()   # melee sets (game/side_view.gd: the true view, SpriteOb.side): a man in hand to hand is drawn with his unit's
var _side_tab := PackedInt32Array()   # melee set by base set id (SideView.table()), the sets the sheets have only
var _side_ext := PackedInt32Array()   # the texture path: per man 4096 x his melee set (block 10, added to his stair height)
var _side_seen := 0                   # men on a melee set at the last upload (statistics)


## The melee sets are drawn: the oblique view with the sheets loaded (the sets are in assets/sprites_ob only) and `--side` not 0.
func _side_on() -> bool:
	return SpriteOb.side and SpriteOb.source == "sprites_ob"


func _side_avail(mset: int) -> bool:
	return mset < SpriteOb.cells.size() and SpriteOb.cells[mset].w > 0.0


## One man's look word (set + 64 x palette) with his melee set (0: his unit's own).
func _man_look(i: int) -> int:
	var u: int = sim.unit_of[i]
	var m: int = _side.side[i]
	return _unit_look[u] if m == 0 else _unit_look[u] - (_unit_look[u] & 63) + m


## The men whose melee set changed at the look go into the CPU buffer's look column (the run fill of _build_runs wrote their
## unit's); the texture path's per-man block 10 carries it (_upload_gpu).
func _side_apply() -> void:
	_side_seen = _side.swapped
	if cpu_fed and _n_inst > 0:
		for i in _side.changed:
			_cbuf.set_pixel(C_LOOK, i, Color(float(_man_look(i)), 0.0, 0.0))
	elif not cpu_fed:
		if _side_ext.size() != _n_inst:
			_side_ext.resize(_n_inst)
			_side_ext.fill(0)
		for i in _side.changed:
			_side_ext[i] = 4096 * _side.side[i]


## After the runs' look fill was redone (_build_runs): the men on a melee set again.
func _side_reapply() -> void:
	if _side.side.is_empty():
		return
	for i in _side.side.size():
		if _side.side[i] != 0:
			_cbuf.set_pixel(C_LOOK, i, Color(float(_man_look(i)), 0.0, 0.0))


func _duel_on() -> bool:
	return SpriteOb.anim and SpriteOb.duel


## Copy the sim arrays to the GPU (the path in use). Call once after each tick.
func upload() -> void:
	var t0 := Time.get_ticks_usec()
	if sim.n_eg > 0:
		_refresh_engines()
	var nu: int = sim.n_units
	var tick: int = sim.tick
	for u in nu:
		var under_fire := 4 if tick - sim.u_hit_t[u] < 10 else 0
		var shoot := F_SHOOT if sim.u_ftarget[u] >= 0 else 0
		var ty: int = sim.u_type[u]
		if sim.t_m_gun[ty] != 0 and sim.t_cls[ty] != UT.CLS_ART:
			shoot |= F_GUN
			# (No F_FIRED: the atlas flash frame lit every man of the unit for 0.3 s; the muzzle flash is now the overlay's, one
			# per shot at the man who fired: Overlay._flash_add. A gun man aims and reloads on frames 0, 2, 3.)
			if shot_src != null and u < shot_src.shot_t.size() and tick - shot_src.shot_t[u] < FLASH_TICKS:
				shoot |= F_SHOOT
		var supp: int = sim.supp_state(u)
		_flags[u] = (sim.u_side[u] & 1) | (2 if selected_units.has(u) else 0) | under_fire | shoot | (F_CROUCH * supp) | _crouch_age(u, supp, tick) | _run_flag(u)
		# (A unit on a wall: its walk's height; in a held building: the building's firing level, ob_z; a unit
		# climbing a ladder or a siege tower: 0, its men's own heights are _stair_lift's.)
		_unit_ext[u] = 0 if sim.u_stair[u] == sim.ST_LADDER else _stand_dm(u, sim.wall_h * 10 / 1024)
		if sim.shp_on != 0 and sim.u_ship[u] >= 0 and sim.sh_unit[sim.u_ship[u]] == u:
			# (the 3D view: a ship's crew stands on her deck, the freeboard game/ship_layer.gd builds her to; the 2D views
			# draw them at the water's level under the deck's drawing, as before)
			var sb: int = sim.u_ship[u]
			_unit_ext[u] = roundi(SeaShip3D.shore_deck(sim.sh_key[sb], float(sim.sh_len[sb]), float(sim.sh_beam[sb])) * 10.0)
	_stair_lift()
	# Engines follow the soldiers in every array.
	var xs: PackedInt32Array = sim.pos_x
	var ys: PackedInt32Array = sim.pos_y
	var pxs: PackedInt32Array = sim.prev_x
	var pys: PackedInt32Array = sim.prev_y
	var fs: PackedInt32Array = sim.facing
	var sts: PackedInt32Array = _update_yaw() if follow_heading else sim.state
	var fs_own := false
	if _duel_on():
		# Men fight on the sim's beat (duel_view.gd): the swing in the fighters' state words, their facings turned.
		_duel.look(sim, sts)
		sts = _duel.sts
		fs = _duel.fs
		fs_own = _duel.owns
	if _side_on():
		if _side_tab.is_empty():
			_side_tab = SideView.table()
		_side.look(sim, _side_tab, _side_avail)
		if not _side.changed.is_empty():
			_side_apply()
	if sim.n_eng > 0:
		fs_own = true
		for e in sim.n_eng:
			_e_state[e] = _engine_view_state(e)
		xs = xs + sim.e_x
		ys = ys + sim.e_y
		pxs = pxs + sim.e_px
		pys = pys + sim.e_py
		fs = fs + sim.e_face
		sts = sts + _e_state
	if (sim.ch_on != 0 or sim.vis_on != 0) and viewer_side >= 0:
		var copied := false
		for u in nu:
			if not sim.hidden_from(u, viewer_side):
				continue
			if not copied:
				sts = sts.duplicate()
				copied = true
			var base: int = sim.u_slot_base[u]
			for s in sim.u_alive[u]:
				sts[sim.slot_soldier[base + s]] = 5  # (off the field: the shaders skip it)
	sts = _casualties(sts)
	if _duel_on():
		fs = _duel.apply_bodies(fs, fs_own)
	var active: bool = sim.pr_count > 0
	var missiles := active or _pr_was_active  # skip while nothing flies (and nothing flew)
	_pr_was_active = active
	if missiles and _pr_cap > 0:
		_pr_heights()
	if cpu_fed:
		_upload_cpu(xs, ys, pxs, pys, fs, sts, missiles)
	else:
		_upload_gpu(xs, ys, pxs, pys, fs, sts, missiles)
	upload_us = Time.get_ticks_usec() - t0


## The oblique view: the men of a unit going up (u_stair 3) or down (1) a stone wall's stair stand on its flight
## (CityDraw.stair_flights, the run battlekit's flight is drawn on): on the walkway or in a tower at the walk's height,
## else by their distance along the run from the foot (0) to the landing (the walk's height), 0 off to the side of
## it; their unit's own lift is 0 meanwhile. View only (reads the sim).
func _stair_lift() -> void:
	for i in _man_ext_on:
		_man_ext[i] = 0
	_man_ext_on.clear()
	var hm := float(sim.wall_h) / 1024.0
	for u in sim.n_units:
		var mode: int = sim.u_stair[u]
		if mode == sim.ST_LADDER and sim.u_alive[u] > 0:
			# (On a ladder or a siege tower's lanes: the men up on the walk are at its height, the men still
			# below, queueing at the foot, on the ground: the unit's wall height lifted all of them.)
			var lb: int = sim.u_slot_base[u]
			var wdm := roundi(hm * 10.0)
			for sl in sim.u_alive[u]:
				var li: int = sim.slot_soldier[lb + sl]
				var lk: int = sim.obs_kind(sim.pos_x[li], sim.pos_y[li])
				if lk == MapGen.C_WALK or lk == MapGen.C_TOWER:
					_man_ext[li] = wdm
					_man_ext_on.append(li)
			continue
		if _flights.is_empty() or (mode != 1 and mode != 3) or sim.u_alive[u] <= 0:
			continue
		var fi: int = sim.u_sseg[u] * 2 + sim.u_send[u]
		if fi < 0 or fi >= _flights.size() or not _flights[fi][5]:
			continue   # (no flight drawn there: the unit's own lift)
		_unit_ext[u] = 0
		var f: Array = _flights[fi]
		var s: Vector2 = f[0]
		var inw: Vector2 = f[1]
		var al := Vector2(-inw.y, inw.x)
		var cf: float = f[2]
		var cl: float = f[3]
		var base: int = sim.u_slot_base[u]
		for sl in sim.u_alive[u]:
			var i: int = sim.slot_soldier[base + sl]
			var x: int = sim.pos_x[i]
			var y: int = sim.pos_y[i]
			var kd: int = sim.obs_kind(x, y)
			var h := hm
			if kd != MapGen.C_WALK and kd != MapGen.C_TOWER:
				var q := Vector2(x, y) / 1024.0 - s
				h = 0.0 if absf(q.dot(al)) > CityDraw.FLIGHT_HW + 0.75 else hm * clampf((cf - q.dot(inw)) / (cf - cl), 0.0, 1.0)
			var dm := roundi(h * 10.0)
			if dm > 0:
				_man_ext[i] = dm
				_man_ext_on.append(i)


# --- Bodies on the table (tabletop pass 1, rewritten 2026-11-06) ----------------------------------------------------------
# The first tick a man is seen dead (state 4) the view records him: where he fell (the sim's position and facing for that man
# at that tick), his side and the tick. The shaders draw a state-4 man at his own position with his previous place set to
# it, as the top-down sprite lying on the board (his last death frame), under the living (layer 0; in 3D by depth); the
# sim never moves or turns a dead man and the unit's slots (removed from them at his death) never reach him. No fade, no
# per-unit cap: when more than CAS_TOTAL lie on the field the oldest go into the ground, their sink riding in the state
# word's heading code (4 + 16 x 32..1, soldiers.gdshaderinc), and are then sent off the field (state 5).
var _cas_dt := PackedInt32Array()       # per man: tick he was first seen dead, -1 alive, -2 gone from the table
var _cas_x := PackedInt32Array()        # per man: where he fell (sim units), from the tick he was first seen dead
var _cas_y := PackedInt32Array()
var _cas_f := PackedInt32Array()        # per man: his facing then (1024 = a turn)
var _cas_s := PackedInt32Array()        # per man: his side
var _cas_sink := PackedInt32Array()     # per man: tick his sink began (-1 not sinking)
var _cas_at := PackedInt32Array()       # per man: the tick his fall began for the view (the first look; long ago for the dead found at the start)
const CAS_ANIM := 12                    # ticks the state word carries the fall's age (soldiers3d.gdshaderinc: dagec)
var _cas_first := PackedInt32Array()    # per unit: its first man
var _cas_n := PackedInt32Array()        # per unit: its men
var _cas_seen := PackedInt32Array()     # per unit: alive count at the last look (-1 none yet)
var _cas_q := PackedInt32Array()        # bodies, oldest first (from _cas_gh: still on the table)
var _cas_h := 0                         # first body not sinking
var _cas_gh := 0                        # first body not gone (_cas_gh .. _cas_h: sinking)
var _cas_total := 0                     # bodies on the table (sinking ones included)
var _cas_gone := PackedInt32Array()     # men sent off the table
var _cas_tick := -1
var cas_us := 0                         # microseconds the last pass cost (benchmarks)


func _cas_init() -> void:
	var nu: int = sim.n_units
	_cas_dt.resize(sim.n)
	_cas_dt.fill(-1)
	_cas_x.resize(sim.n)
	_cas_y.resize(sim.n)
	_cas_f.resize(sim.n)
	_cas_s.resize(sim.n)
	_cas_sink.resize(sim.n)
	_cas_sink.fill(-1)
	_cas_at.resize(sim.n)
	_cas_at.fill(-1)
	_cas_first.resize(nu)
	_cas_first.fill(0)
	_cas_n.resize(nu)
	_cas_n.fill(0)
	_cas_seen.resize(nu)
	_cas_seen.fill(-1)
	for i in sim.n:
		var u: int = sim.unit_of[i]
		if _cas_n[u] == 0:
			_cas_first[u] = i
		_cas_n[u] += 1
	_cas_q.clear()
	_cas_gone.clear()
	_cas_h = 0
	_cas_gh = 0
	_cas_total = 0


## Where man i lies (sim units; Vector3i x, y, facing) if he is a body on the table, else (0, 0, -1).
func body_record(i: int) -> Vector3i:
	if i < 0 or i >= _cas_dt.size() or _cas_dt[i] < 0:
		return Vector3i(0, 0, -1)
	return Vector3i(_cas_x[i], _cas_y[i], _cas_f[i])


## The state words with the bodies applied (a copy only while some sink or are gone).
func _casualties(sts: PackedInt32Array) -> PackedInt32Array:
	var t0 := Time.get_ticks_usec()
	var tick: int = sim.tick
	if tick < _cas_tick or _cas_dt.size() != sim.n:
		_cas_init()   # (a restore or a new sim: start again)
	_cas_tick = tick
	var nu: int = sim.n_units
	for u in nu:
		var alive: int = sim.u_alive[u]
		if alive == _cas_seen[u]:
			continue
		var first_look: bool = _cas_seen[u] < 0
		_cas_seen[u] = alive
		var f: int = _cas_first[u]
		for i in range(f, f + _cas_n[u]):
			if _cas_dt[i] == -1 and sim.state[i] == 4:
				_cas_dt[i] = tick
				_cas_at[i] = tick - 1000 if first_look else tick
				_cas_x[i] = sim.pos_x[i]
				_cas_y[i] = sim.pos_y[i]
				_cas_f[i] = sim.facing[i]
				_cas_s[i] = sim.u_side[u]
				_cas_q.append(i)
				_cas_total += 1
	while _cas_q.size() - _cas_h > cas_cap:
		_cas_sink[_cas_q[_cas_h]] = tick
		_cas_h += 1
	while _cas_gh < _cas_h and tick - _cas_sink[_cas_q[_cas_gh]] >= CAS_SINK:
		var gi: int = _cas_q[_cas_gh]
		_cas_dt[gi] = -2
		_cas_gone.append(gi)
		_cas_total -= 1
		_cas_gh += 1
	if _cas_gh > 2048:
		_cas_q = _cas_q.slice(_cas_gh)
		_cas_h -= _cas_gh
		_cas_gh = 0
	# The animation pilot: the men dead for under CAS_ANIM ticks (the queue's tail) carry the tick of their fall in the state word.
	var fresh := _cas_q.size()
	if SpriteOb.anim:
		while fresh > _cas_gh and tick - _cas_at[_cas_q[fresh - 1]] < CAS_ANIM:
			fresh -= 1
	if _cas_gh >= _cas_h and _cas_gone.is_empty() and fresh >= _cas_q.size():
		cas_us = Time.get_ticks_usec() - t0
		return sts
	sts = sts.duplicate()
	for i in _cas_gone:
		sts[i] = 5
	for k in range(_cas_gh, _cas_h):
		var i: int = _cas_q[k]
		sts[i] = 4 + 16 * maxi(1, 32 - (tick - _cas_sink[i]) * 32 / CAS_SINK)
	for k in range(fresh, _cas_q.size()):
		var i: int = _cas_q[k]
		var sk: int = (sts[i] >> 4) if k < _cas_h else 0
		sts[i] = 4 + 16 * (sk + 64 * (1 + posmod(_cas_at[i] - 1, 1000) + (1024 if _duel_on() and _duel.killed(i) != 0 else 0)))
	cas_us = Time.get_ticks_usec() - t0
	return sts


## The state words of the soldiers: state + 16 x the drawn-heading code (see
## soldiers.gdshaderinc) for the men drawn off the sim's facing. Runs once a
## tick; a unit with no order, settled, not turning and with no man still
## overridden costs nothing. View only: reads the sim, writes only its own
## arrays.
func _update_yaw() -> PackedInt32Array:
	var tick: int = sim.tick
	if sim == _yaw_sim and tick == _yaw_tick and _yaw_out.size() == sim.state.size():
		return _yaw_out if _yaw_users > 0 else sim.state
	var n: int = sim.n
	var nu: int = sim.n_units
	var gap := tick - _yaw_tick
	if sim != _yaw_sim or _yc.size() != n or gap < 1 or gap > YAW_WIN:
		_yaw_sim = sim
		_yc.resize(n)
		_yc.fill(-1)
		_yd.resize(n)
		_yd.fill(0)
		_yu_seen = sim.u_face.duplicate()
		_yu_ovr.resize(nu)
		_yu_ovr.fill(0)
		_ring_x.clear()
		_ring_y.clear()
		for k in YAW_RING:
			_ring_x.append(sim.pos_x.duplicate())
			_ring_y.append(sim.pos_y.duplicate())
	else:
		for t in range(_yaw_tick + 1, tick):
			_ring_x[t % YAW_RING] = sim.prev_x.duplicate()  # (ticks the view skipped)
			_ring_y[t % YAW_RING] = sim.prev_y.duplicate()
		_ring_x[tick % YAW_RING] = sim.pos_x.duplicate()
		_ring_y[tick % YAW_RING] = sim.pos_y.duplicate()
	_yaw_tick = tick
	var old_x: PackedInt32Array = _ring_x[posmod(tick - YAW_WIN, YAW_RING)]
	var old_y: PackedInt32Array = _ring_y[posmod(tick - YAW_WIN, YAW_RING)]
	var px: PackedInt32Array = sim.pos_x
	var py: PackedInt32Array = sim.pos_y
	var fc: PackedInt32Array = sim.facing
	var st: PackedInt32Array = sim.state
	var ss: PackedInt32Array = sim.slot_soldier
	var offx: PackedInt32Array = sim.off_x
	var offy: PackedInt32Array = sim.off_y
	var out: PackedInt32Array = st
	var copied := false
	var cap := yaw_cap
	var users := 0
	for u in nu:
		var alive: int = sim.u_alive[u]
		var uf: int = sim.u_face[u]
		var turned := uf != _yu_seen[u]
		var march: bool = sim.u_order[u] != 0
		if alive <= 0 or not (turned or march or sim.u_settled[u] == 0 or _yu_ovr[u] != 0):
			continue
		var base: int = sim.u_slot_base[u]
		var ax: int = sim.u_ax[u]
		var ay: int = sim.u_ay[u]
		var useen: int = _yu_seen[u]
		var cnt := 0
		for s in alive:
			var i: int = ss[base + s]
			var yc: int = _yc[i]
			if st[i] != 0:
				if yc >= 0:
					_yc[i] = -1
					_yd[i] = 0
				continue
			var f: int = fc[i]
			var cur: int = yc
			if yc < 0:
				cur = useen if turned else f
			var tgt := f
			var dx: int = px[i] - old_x[i]
			var dy: int = py[i] - old_y[i]
			if dx * dx + dy * dy >= YAW_LARGE_D * YAW_LARGE_D:
				var large := march
				if not large:
					var qx: int = ax + offx[base + s] - px[i]
					var qy: int = ay + offy[base + s] - py[i]
					large = qx * qx + qy * qy >= YAW_LARGE_P * YAW_LARGE_P
				if large:
					tgt = int(roundf(atan2(float(dy), float(dx)) * (1024.0 / TAU))) & 1023
			var stp := clampi(((tgt - cur + 512) & 1023) - 512, -cap, cap)
			var nw := (cur + stp) & 1023
			if stp == 0 and nw == f:
				if yc >= 0:
					_yc[i] = -1
					_yd[i] = 0
				continue
			_yc[i] = nw
			_yd[i] = stp
			if not copied:
				copied = true
				out = st.duplicate()
			out[i] = 16 * (1 + nw + 1024 * (stp + 64))
			cnt += 1
		_yu_ovr[u] = cnt
		_yu_seen[u] = uf
		users += cnt
	_yaw_users = users
	_yaw_out = out
	return out


## Test aid: the heading man i is drawn at (angle units, 1024 a turn) at
## interpolation a (1 = this tick), the sim's facing when not overridden.
func drawn_yaw(i: int, a := 1.0) -> float:
	if i < _yc.size() and _yc[i] >= 0 and sim.state[i] == 0:
		return float(_yc[i]) - float(_yd[i]) * (1.0 - a)
	return float(sim.facing[i])


## Test aid: the atlas action the shader (soldiers.gdshaderinc atlas_frame)
## picks for a formed man who moved v this tick (sim units) at heading
## `ang` (angle units, 1024 a turn) on a set with its own re-form frames:
## 1 walk (a march), 4 sidestep (a step to his left; `mirrored` for a step
## to his right), 5 backstep. The same rule as the shader's, kept in step by
## tests/soldier_facing_test.gd.
static func step_action(v: Vector2, ang: float) -> Dictionary:
	var moved := v.length()
	if moved < 20.0:
		return {"action": 0, "mirrored": false}
	var a := ang * TAU / 1024.0
	var fwd := Vector2(cos(a), sin(a))
	var along := v.dot(fwd)
	if along < -0.5 * moved:
		return {"action": 5, "mirrored": false}
	if along < 0.5 * moved:
		var left := v.dot(Vector2(-fwd.y, fwd.x)) < 0.0
		return {"action": 4, "mirrored": not left}
	return {"action": 1, "mirrored": false}


## An engine's view state (see ENGINE_OK): from its sim state and, while
## its unit shoots, how far its reload has come.
func _engine_view_state(e: int) -> int:
	var es: int = sim.e_state[e]
	if es == 3:
		return 5  # a reinforcement's, not on the field: skipped like S_OFF
	if es == 1:
		return ENGINE_OUT
	if es != 0:
		return ENGINE_LEFT
	var u: int = sim.e_unit[e]
	if u < 0 or (sim.u_ftarget[u] < 0 and sim.u_gtarget[u] < 0):
		return ENGINE_OK
	var ty: int = sim.u_type[u]
	var need := UT.stat(ty, "m_reload") * UT.stat(ty, "crew")
	var r: int = sim.e_reload[e]
	if need <= 0 or r >= need:
		return ENGINE_SHOOT
	var pct := r * 100 / need
	return ENGINE_SHOOT + (1 if pct < 12 else (2 if pct < 45 else 3))


func _upload_gpu(xs: PackedInt32Array, ys: PackedInt32Array, pxs: PackedInt32Array, pys: PackedInt32Array,
		fs: PackedInt32Array, sts: PackedInt32Array, missiles: bool) -> void:
	var gflags := _flags.duplicate()
	var gelook := PackedInt32Array()
	gelook.resize(sim.n_units)
	for u in sim.n_units:
		# (bits 4-5 of the CPU-path flags, fired / gun, move up past the palette bits to 22 / 23)
		gflags[u] = (gflags[u] & 15) | ((gflags[u] & (F_FIRED | F_GUN)) << 18)
		gflags[u] |= (_unit_sprite[u] << 4) | (_unit_engine[u] << 8) | (_unit_look[u] << 12)
		gelook[u] = (_unit_elook[u] & 63) + 64 * _unit_ext[u] + CROUCH_B8 * ((_flags[u] / F_CROUCH) & 3)
	var block := _rows * TEX_W * 4
	var arrays: Array = [xs, ys, pxs, pys, fs, sts, sim.unit_of + sim.e_unit if sim.n_eng > 0 else sim.unit_of, gflags, gelook]
	arrays.append(_order_gpu(ys))
	arrays.append(_man_ext + _side_ext if _side_ext.size() == _man_ext.size() else _man_ext)
	_image.set_data(TEX_W, _blocks * _rows, false, Image.FORMAT_RGBA8, _pack(arrays, block))
	_tex.update(_image)
	if missiles:
		var pblock := _pr_rows * TEX_W * 4
		_pr_image.set_data(TEX_W, PR_BLOCKS * _pr_rows, false, Image.FORMAT_RGBA8, _pack([
			sim.pr_sx, sim.pr_sy, sim.pr_x, sim.pr_y, sim.pr_t0, sim.pr_t1, sim.pr_unit,
			_pr_flags, sim.pr_ak, _pr_hpack], pblock))
		_pr_tex.update(_pr_image)


func _upload_cpu(xs: PackedInt32Array, ys: PackedInt32Array, pxs: PackedInt32Array, pys: PackedInt32Array,
		fs: PackedInt32Array, sts: PackedInt32Array, missiles: bool) -> void:
	if _n_inst > 0:
		_column(_cbuf, _ccol, C_CUR_X, xs, _n_inst)
		_column(_cbuf, _ccol, C_CUR_Y, ys, _n_inst)
		_column(_cbuf, _ccol, C_PREV_X, pxs, _n_inst)
		_column(_cbuf, _ccol, C_PREV_Y, pys, _n_inst)
		_column(_cbuf, _ccol, C_A, fs, _n_inst)
		_column(_cbuf, _ccol, C_B, sts, _n_inst)
		for r in range(0, _runs.size(), 3):
			_cbuf.fill_rect(Rect2i(C_FLAGS, _runs[r], 1, _runs[r + 1]), Color(float(_flags[_runs[r + 2]]), 0.0, 0.0))
		_ext_cpu()
		_kneel_pack()
		if v3d_mm != null:
			var vbuf := _cbuf.get_data().to_float32_array()
			v3d_mm.buffer = vbuf
			if figs != null:
				figs.update(vbuf)   # (the 3D figures, game/figures3d.gd: their units' rows of the same buffer)
	# Missiles: a slot's data is fixed from firing to landing (the shader
	# interpolates), so upload only when a missile was fired or landed.
	if missiles and _pr_cap > 0 and (sim.pr_t0 != _pr_t0_seen or sim.pr_t1 != _pr_t1_seen):
		_pr_t0_seen = sim.pr_t0.duplicate()
		_pr_t1_seen = sim.pr_t1.duplicate()
		_pr_fit()
		var m := _pr_n
		if m == 0:
			return
		_column(_pr_cbuf, _pr_ccol, C_CUR_X, sim.pr_sx, m)
		_column(_pr_cbuf, _pr_ccol, C_CUR_Y, sim.pr_sy, m)
		_column(_pr_cbuf, _pr_ccol, C_PREV_X, sim.pr_x, m)
		_column(_pr_cbuf, _pr_ccol, C_PREV_Y, sim.pr_y, m)
		_column(_pr_cbuf, _pr_ccol, C_A, sim.pr_t0, m)
		_column(_pr_cbuf, _pr_ccol, C_B, sim.pr_t1, m)
		_column(_pr_cbuf, _pr_ccol, C_FLAGS, _pr_hs, m)
		_column(_pr_cbuf, _pr_ccol, C_LOOK, _pr_he, m)
		var pu: PackedInt32Array = sim.pr_unit.slice(0, m)
		var pa: PackedInt32Array = sim.pr_ak.slice(0, m)
		if pu != _pr_unit_seen or pa != _pr_ak_seen:
			# The shooters' flags (side + 2 x kind) per slot; slots change
			# hands only when missiles are fired.
			var nu: int = _pr_flags.size()
			for i in m:
				var u := pu[i]
				_pr_code[i] = float(_pr_flags[u]) if u >= 0 and u < nu else 0.0
				if pa[i] >= 0 and _ak_fire.has(pa[i]):
					_pr_code[i] += 16.0  # a fire missile
			_pr_unit_seen = pu
			_pr_ak_seen = pa
			_pr_ccol.set_data(1, m, false, Image.FORMAT_RF, _pr_code.to_byte_array())
			_pr_cbuf.blit_rect(_pr_ccol, Rect2i(0, 0, 1, m), Vector2i(C_SPRITE, 0))
		var pbuf := _pr_cbuf.get_data().to_float32_array()
		_pr_mm_cpu.buffer = pbuf
		if v3d_pr_mm != null:
			v3d_pr_mm.instance_count = _pr_n
			v3d_pr_mm.buffer = pbuf


## The oblique view, texture path: the instances in draw order, the men sorted by ground y (farther first), with native
## calls only: per man a 64-bit key, y in the high half and his index in the low (an image two pixels wide: the index
## column built once, the y column blitted in), sorted, the low halves read back.
func _order_gpu(ys: PackedInt32Array) -> PackedInt32Array:
	var t0 := Time.get_ticks_usec()
	var n := _n_inst
	if n == 0:
		return PackedInt32Array()
	if _ord_img == null or _ord_img.get_height() != n:
		var idx := PackedInt32Array()
		idx.resize(n)
		for i in n:
			idx[i] = i
		_ord_idx = Image.create_from_data(1, n, false, Image.FORMAT_RGBA8, idx.to_byte_array())
		_ord_img = Image.create(2, n, false, Image.FORMAT_RGBA8)
		_ord_img.blit_rect(_ord_idx, Rect2i(0, 0, 1, n), Vector2i.ZERO)
	var yb := ys
	if yb.size() != n:
		yb = ys.slice(0, n)
		yb.resize(n)
	_ord_img.blit_rect(Image.create_from_data(1, n, false, Image.FORMAT_RGBA8, yb.to_byte_array()), Rect2i(0, 0, 1, n), Vector2i(1, 0))
	var keys := _ord_img.get_data().to_int64_array()
	keys.sort()
	var srt := Image.create_from_data(2, n, false, Image.FORMAT_RGBA8, keys.to_byte_array())
	var out := srt.get_region(Rect2i(0, 0, 1, n)).get_data().to_int32_array()
	order_us = Time.get_ticks_usec() - t0
	return out


## The oblique view, CPU-fed path: the buffer's rows a unit at a time, the units by their centre's y (farther first);
## a unit facing the camera (south) has its rows reversed, so its rear rank is drawn first. The sprite column carries
## each run's wall walk height (sprite + 16 x dm). Native blits only (a few per unit).
func _order_cpu() -> void:
	var t0 := Time.get_ticks_usec()
	var keys := PackedInt64Array()
	for r in range(0, _runs.size(), 3):
		var u := _runs[r + 2]
		var spr := _unit_sprite[u] if _runs[r] < sim.n else _unit_engine[u]
		_cbuf.fill_rect(Rect2i(C_SPRITE, _runs[r], 1, _runs[r + 1]), Color(float(spr + 16 * _unit_ext[u]), 0.0, 0.0))
		keys.append((int(sim.u_cy[u]) + 4194304) * 8192 + r / 3)
	for i in _man_ext_on:
		# (A man on a stair's flight: his own height, _stair_lift.)
		_cbuf.set_pixel(C_SPRITE, i, Color(float(_unit_sprite[sim.unit_of[i]] + 16 * _man_ext[i]), 0.0, 0.0))
	keys.sort()
	var at := 0
	for kk in keys:
		var r: int = (kk % 8192) * 3
		var first := _runs[r]
		var cnt := _runs[r + 1]
		var u := _runs[r + 2]
		if cnt > 1 and first < sim.n and sin(float(sim.u_face[u]) * TAU / 1024.0) > 0.0:
			var reg := _cbuf.get_region(Rect2i(0, first, STRIDE, cnt))
			reg.flip_y()
			_cbuf2.blit_rect(reg, Rect2i(0, 0, STRIDE, cnt), Vector2i(0, at))
		else:
			_cbuf2.blit_rect(_cbuf, Rect2i(0, first, STRIDE, cnt), Vector2i(0, at))
		at += cnt
	order_us = Time.get_ticks_usec() - t0


## The 3D view, CPU-fed buffer: the sprite column carries each run's height (sprite + 16 x dm: a wall walk, a held building's
## level) and a man on a stair's or a ladder's flight his own (as _order_cpu does, without the reorder: depth sorts the men).
func _ext_cpu() -> void:
	for r in range(0, _runs.size(), 3):
		var u := _runs[r + 2]
		var spr := _unit_sprite[u] if _runs[r] < sim.n else _unit_engine[u]
		_cbuf.fill_rect(Rect2i(C_SPRITE, _runs[r], 1, _runs[r + 1]), Color(float(spr + 16 * _unit_ext[u]), 0.0, 0.0))
	for i in _man_ext_on:
		_cbuf.set_pixel(C_SPRITE, i, Color(float(_unit_sprite[sim.unit_of[i]] + 16 * _man_ext[i]), 0.0, 0.0))


## CPU path: the missile MultiMesh covers the slots in use so far, in steps
## of PR_STEP (the sim's free list is last in, first out, so the slots in
## use stay at the bottom; a battle rarely needs more than a few hundred).
func _pr_fit() -> void:
	var t1: PackedInt32Array = sim.pr_t1
	if _pr_n >= _pr_cap or t1.slice(_pr_n) == _pr_free_tail.slice(_pr_n):
		return
	var top := _pr_cap - 1
	while top >= _pr_n and t1[top] < 0:
		top -= 1
	_pr_n = mini(_pr_cap, (top / PR_STEP + 1) * PR_STEP)
	_pr_mm_cpu.instance_count = _pr_n
	_pr_cbuf = Image.create(STRIDE, _pr_n, false, Image.FORMAT_RF)
	_pr_ccol = Image.create(1, _pr_n, false, Image.FORMAT_RF)
	_pr_code.resize(_pr_n)
	_pr_unit_seen = PackedInt32Array()
	_pr_ak_seen = PackedInt32Array()


## Column c of the buffer image `buf` = the ints of `a` as floats (exact
## below 2^24 in magnitude), with native calls only.
static func _column(buf: Image, col: Image, c: int, a: PackedInt32Array, count: int) -> void:
	if a.size() != count:
		a = a.slice(0, count)
		a.resize(count)
	col.set_data(1, count, false, Image.FORMAT_RF, PackedFloat32Array(Array(a)).to_byte_array())
	buf.blit_rect(col, Rect2i(0, 0, 1, count), Vector2i(c, 0))


static func _pack(arrays: Array, block: int) -> PackedByteArray:
	var out := PackedByteArray()
	for a in arrays:
		var b: PackedByteArray = (a as PackedInt32Array).to_byte_array()
		out.append_array(b)
		if b.size() < block:
			var pad := PackedByteArray()
			pad.resize(block - b.size())
			out.append_array(pad)
	return out


## A missile's heights above the ground (view only), for the slots fired since the last call: the height a man stands at (a wall
## walk: `wall_h`, as `_unit_ext` lifts the men on it) at the firing point (the shooter's, else the point's cell: walk, tower,
## stair) and at the landing point (the unit aimed at, else the point's cell). The shaders fly the shot from one to the other.
## Testing aid (before / after shots): false draws every missile from and to the ground, as before.
static var missile_heights := true


func _pr_heights() -> void:
	if not missile_heights or sim.pr_t0 == _pr_h_t0:
		return
	var wdm: int = sim.wall_h * 10 / 1024
	var t0: PackedInt32Array = sim.pr_t0
	var t1: PackedInt32Array = sim.pr_t1
	var limit := mini(_pr_cap, _pr_hi + sim.pr_count + 1)
	var hi := _pr_hi
	for i in limit:
		if t0[i] == _pr_h_t0[i]:
			continue
		_pr_h_t0[i] = t0[i]
		if t1[i] < 0:
			continue
		var hs := _end_dm(sim.pr_unit[i], sim.pr_sx[i], sim.pr_sy[i], wdm)
		var he := _end_dm(sim.pr_tu[i], sim.pr_x[i], sim.pr_y[i], wdm)
		if i < sim.pr_wh.size() and sim.pr_wh[i] > 0:
			he = (sim.pr_wh[i] - 1) * 10 / 1024  # (a stone that strikes a work on its way: up its face, 2026-11-06)
		_pr_hs[i] = hs
		_pr_he[i] = he
		_pr_hpack[i] = hs + 1024 * he
		hi = maxi(hi, i + 1)
	_pr_hi = hi


## The height (dm) unit u stands at as the men are drawn: on a wall `wdm`, in a held building its firing level (ob_z);
## else 0.
func _stand_dm(u: int, wdm: int) -> int:
	if sim.u_wall[u] > 0:
		return wdm
	if sim.occ_on != 0 and sim.u_occ[u] > 0:
		var b: int = sim.u_occ[u] - 1
		return BattleKit.held_dm.get(b, sim.ob_z[b])   # (the piece's drawn deck, else the sim's firing level)
	return 0


## A missile end's height (dm): the unit's (shooter or aimed at) where it stands at one height, else the point's cell.
func _end_dm(u: int, x: int, y: int, wdm: int) -> int:
	if u >= 0 and u < sim.n_units and sim.u_stair[u] != sim.ST_LADDER:
		var h := _stand_dm(u, wdm)
		if h > 0:
			return h
	return point_dm(sim, x, y)


## The height (dm) things at a point are drawn at (view only): the wall walk's or a tower's `wall_h`, half of it on a stair,
## the firing level (ob_z) in a held building, a live siege tower's deck (the shots it takes land on its body), else 0.
static func point_dm(bs, x: int, y: int) -> int:
	var wdm: int = bs.wall_h * 10 / 1024
	if bs.obs_on != 0:
		var k: int = bs.obs_kind(x, y)
		if k == MapGen.C_WALK or k == MapGen.C_TOWER:
			return wdm
		if k == MapGen.C_STAIR:
			return wdm / 2
		if k == MapGen.C_BUILDING and bs.occ_on != 0:
			var ob: int = bs.occ_bg[(y >> 11) * bs.ob_w + (x >> 11)] - 1
			if ob >= 0 and bs.ob_u[ob] != 0:
				return BattleKit.held_dm.get(ob, bs.ob_z[ob])
	for q in bs.n_eq:
		if bs.q_kind[q] != bs.EQ_TOWER or bs.q_state[q] == bs.Q_WRECKED:
			continue
		var c: Vector2i = bs.eq_centre(q)
		var r: int = bs.EQ_DEPTH2[bs.EQ_TOWER] * 5 / 4   # (the tower's side is 2 x EQ_DEPTH2: the box's corner reach)
		if absi(x - c.x) <= r and absi(y - c.y) <= r:
			return wdm
	return 0


## Instance i's index for the texture path's shaders (INSTANCE_CUSTOM: i =
## x + 2048 * y, each part exact even at half precision). The shaders avoid
## INSTANCE_ID (gl_InstanceID) and uint / bitwise maths: an Android tablet's
## Chrome drew no soldiers at all with them (2026-10-07) while other devices
## did (that alone did not fix it; see the CPU-fed path).
static func _index_data(i: int) -> Color:
	return Color(float(i % 2048), float(i / 2048), 0.0, 0.0)


## alpha: interpolation between the previous and the current tick.
func set_alpha(a: float) -> void:
	var now := float(sim.tick) - 1.0 + a
	for m in _materials:
		m.set_shader_parameter("alpha", a)
		m.set_shader_parameter("now", now)
	# Positions on screen are those of tick (sim.tick - 1) + alpha.
	_pr_mat.set_shader_parameter("now", now)
	alpha = a


## The command line's user args plus, on the web, the page URL's query
## ("?soldiers=cpu" reads as "--soldiers=cpu").
static func _launch_args() -> Array:
	var args := Array(OS.get_cmdline_user_args())
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String and q.length() > 1:
			for kv in (q as String).substr(1).split("&"):
				args.append("--" + kv)
	return args


## "cpu" or "gpu" when --soldiers= forces a path ("model" is the texture path), else "".
static func forced_path() -> String:
	for a in _launch_args():
		if str(a).begins_with("--soldiers="):
			var v := str(a).get_slice("=", 1).to_lower()
			if v == "cpu" or v == "gpu":
				return v
			if v == "model":
				return "gpu"   # (the 3D figures, game/figures3d.gd, need the vertex texture reads: the texture path, whatever the saved preference says)
	return ""


## The remembered choice: "cpu" (compatible, CPU-fed) or "auto" (texture
## path, falling back by itself).
static func load_pref() -> String:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS) != OK:
		return "auto"
	return "cpu" if str(cf.get_value("video", "soldiers", "auto")) == "cpu" else "auto"


static func save_pref(v: String) -> void:
	var cf := ConfigFile.new()
	cf.load(SETTINGS)
	cf.set_value("video", "soldiers", v)
	cf.save(SETTINGS)


## Unit quad; the shaders place and size it (UV carries the corner).
func _make_quad() -> ArrayMesh:
	var verts := PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)])
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var idx := PackedInt32Array([0, 1, 2, 0, 2, 3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


## Top-down placeholder sprites facing +x, greyscale so the shader can tint
## them per side and state: sword and shield, spear, long pike, bow,
## javelins, horse and rider, artillery crew, bolt thrower, stone thrower,
## camel and rider, war elephant with its tower and crew.
static func _make_atlas() -> ImageTexture:
	if _atlas_cache != null:
		return _atlas_cache
	var cw := int(CELL_W * ATLAS_PX_PER_M)
	var ch := int(CELL_H * ATLAS_PX_PER_M)
	var img := Image.create(cw * SPRITES, ch, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for spr in SPRITES:
		for py in ch:
			for px in cw:
				var p := Vector2(CELL_X0 + (px + 0.5) / ATLAS_PX_PER_M,
					CELL_Y0 + (py + 0.5) / ATLAS_PX_PER_M)
				var col := _sprite_pixel(spr, p)
				if col.a > 0.0:
					img.set_pixel(spr * cw + px, py, col)
	_atlas_cache = ImageTexture.create_from_image(img)
	return _atlas_cache


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Colour of sprite `spr` at local point p (metres, x forward, y right).
static func _sprite_pixel(spr: int, p: Vector2) -> Color:
	var col := Color(0, 0, 0, 0)
	var light := Color(0.72, 0.72, 0.72)
	var dark := Color(0.18, 0.18, 0.18)
	var white := Color(1, 1, 1)
	var metal := Color(0.92, 0.92, 0.92)
	var wood := Color(0.55, 0.55, 0.55)
	if spr == 7:
		return _bolt_thrower_pixel(p)
	if spr == 8:
		return _stone_thrower_pixel(p)
	if spr == 9:
		return _camel_pixel(p)
	if spr == 10:
		return _elephant_pixel(p)
	if spr == 11:
		return _dog_pixel(p)
	# Body: shoulders (or the horse first) and head.
	if spr == 5:
		var hb := Vector2(p.x / 1.15, p.y / 0.36).length()
		if hb <= 1.0:
			col = Color(0.5, 0.5, 0.5) if hb < 0.86 else dark
		var nk := Vector2((p.x - 1.25) / 0.38, p.y / 0.15).length()
		if nk <= 1.0:
			col = Color(0.5, 0.5, 0.5) if nk < 0.75 else dark
		var rider := Vector2((p.x + 0.1) / 0.22, p.y / 0.36).length()
		if rider <= 1.0:
			col = light if rider < 0.8 else dark
		var hd := p.distance_to(Vector2(-0.07, 0.0))
		if hd <= 0.15:
			col = white if hd < 0.11 else dark
		# Lance held along the right side.
		if _seg_dist(p, Vector2(-0.6, 0.42), Vector2(1.65, 0.42)) < 0.04:
			col = metal
		return col
	var e := Vector2(p.x / 0.27, p.y / 0.44).length()
	if e <= 1.0:
		col = light if e < 0.82 else dark
	var hd2 := p.distance_to(Vector2(0.03, 0.0))
	if hd2 <= 0.17:
		col = white if hd2 < 0.13 else dark
	match spr:
		0:  # big shield across the front, sword on the right
			if p.x >= 0.3 and p.x <= 0.42 and p.y >= -0.47 and p.y <= 0.4:
				var edge := p.x < 0.34 or p.x > 0.38 or p.y < -0.43 or p.y > 0.36
				col = dark if edge else white
			if _seg_dist(p, Vector2(0.1, 0.45), Vector2(0.78, 0.45)) < 0.04:
				col = metal
		1:  # shield on the left, spear forward on the right
			if Vector2((p.x - 0.3) / 0.1, (p.y + 0.22) / 0.27).length() <= 1.0:
				col = white
			if _seg_dist(p, Vector2(-0.4, 0.32), Vector2(2.1, 0.32)) < 0.035:
				col = wood
			if _seg_dist(p, Vector2(2.0, 0.32), Vector2(2.3, 0.32)) < 0.06:
				col = metal
		2:  # long pike levelled forward, small shield
			if p.distance_to(Vector2(0.22, -0.18)) <= 0.18:
				col = white
			if _seg_dist(p, Vector2(-0.7, 0.16), Vector2(4.2, 0.16)) < 0.035:
				col = wood
			if _seg_dist(p, Vector2(4.1, 0.16), Vector2(4.42, 0.16)) < 0.06:
				col = metal
		3:  # bow arc in front, quiver on the back
			var bd := p.distance_to(Vector2(0.05, 0.0))
			if absf(bd - 0.55) < 0.045 and p.x > 0.28:
				col = wood
			if absf(p.x - 0.32) < 0.015 and absf(p.y) < 0.47:
				col = metal
			if p.x >= -0.36 and p.x <= -0.22 and p.y >= 0.1 and p.y <= 0.4:
				col = dark
		4:  # small round shield, two javelins
			if p.distance_to(Vector2(0.25, -0.3)) <= 0.2:
				col = white
			for off in [0.33, 0.43]:
				if _seg_dist(p, Vector2(-0.3, off), Vector2(1.35, off)) < 0.03:
					col = wood
				if _seg_dist(p, Vector2(1.3, off), Vector2(1.48, off)) < 0.045:
					col = metal
		6:  # gun crew: a handspike carried across the body
			if _seg_dist(p, Vector2(0.15, -0.5), Vector2(0.35, 0.5)) < 0.04:
				col = wood
	return col


## Camel and rider from above, facing +x: a long body with the hump under
## the rider, a long neck curving forward to a small head, a bow or sword.
static func _camel_pixel(p: Vector2) -> Color:
	var col := Color(0, 0, 0, 0)
	var body := Color(0.55, 0.55, 0.55)
	var dark := Color(0.18, 0.18, 0.18)
	var hb := Vector2((p.x + 0.15) / 1.2, p.y / 0.4).length()
	if hb <= 1.0:
		col = body if hb < 0.86 else dark
	var hump := Vector2((p.x + 0.25) / 0.42, p.y / 0.3).length()
	if hump <= 1.0:
		col = Color(0.66, 0.66, 0.66) if hump < 0.8 else dark
	if _seg_dist(p, Vector2(0.9, 0.0), Vector2(1.55, 0.0)) < 0.11:
		col = body
	var hd := Vector2((p.x - 1.7) / 0.22, p.y / 0.13).length()
	if hd <= 1.0:
		col = body if hd < 0.75 else dark
	var rider := Vector2((p.x + 0.3) / 0.2, p.y / 0.34).length()
	if rider <= 1.0:
		col = Color(0.72, 0.72, 0.72) if rider < 0.8 else dark
	var head := p.distance_to(Vector2(-0.28, 0.0))
	if head <= 0.14:
		col = Color(1, 1, 1) if head < 0.1 else dark
	if _seg_dist(p, Vector2(-0.7, 0.42), Vector2(0.6, 0.42)) < 0.035:
		col = Color(0.92, 0.92, 0.92)
	return col


## War dog from above, facing +x: a long low body, the head forward with
## ears, a tail behind.
static func _dog_pixel(p: Vector2) -> Color:
	var col := Color(0, 0, 0, 0)
	var coat := Color(0.6, 0.6, 0.6)
	var dark := Color(0.18, 0.18, 0.18)
	var b := Vector2((p.x + 0.05) / 0.42, p.y / 0.17).length()
	if b <= 1.0:
		col = coat if b < 0.82 else dark
	var hd := Vector2((p.x - 0.42) / 0.16, p.y / 0.12).length()
	if hd <= 1.0:
		col = Color(0.72, 0.72, 0.72) if hd < 0.75 else dark
	if _seg_dist(p, Vector2(0.5, 0.0), Vector2(0.62, 0.0)) < 0.05:
		col = dark  # muzzle
	for sgn in [-1.0, 1.0]:
		if p.distance_to(Vector2(0.36, 0.11 * sgn)) <= 0.05:
			col = dark  # ears
	if _seg_dist(p, Vector2(-0.45, 0.0), Vector2(-0.58, 0.08)) < 0.03:
		col = dark  # tail
	return col


## War elephant from above, facing +x: a broad body, ears spread at the
## shoulders, trunk and tusks forward, a tower on its back with its crew.
static func _elephant_pixel(p: Vector2) -> Color:
	var col := Color(0, 0, 0, 0)
	var skin := Color(0.5, 0.5, 0.5)
	var dark := Color(0.16, 0.16, 0.16)
	var light := Color(0.78, 0.78, 0.78)
	var b := Vector2((p.x + 0.2) / 1.5, p.y / 1.0).length()
	if b <= 1.0:
		col = skin if b < 0.9 else dark
	for sgn in [-1.0, 1.0]:
		var ear := Vector2((p.x - 0.95) / 0.35, (p.y - 0.72 * sgn) / 0.5).length()
		if ear <= 1.0:
			col = Color(0.42, 0.42, 0.42) if ear < 0.82 else dark
		if _seg_dist(p, Vector2(1.45, 0.22 * sgn), Vector2(2.2, 0.35 * sgn)) < 0.06:
			col = Color(1, 1, 1)
	var hd := Vector2((p.x - 1.25) / 0.45, p.y / 0.42).length()
	if hd <= 1.0:
		col = skin if hd < 0.85 else dark
	if _seg_dist(p, Vector2(1.6, 0.0), Vector2(2.45, 0.0)) < 0.12:
		col = skin
	# The tower and its crew.
	if absf(p.x + 0.35) <= 0.55 and absf(p.y) <= 0.55:
		var edge := absf(p.x + 0.35) > 0.47 or absf(p.y) > 0.47
		col = dark if edge else light
	for c in [Vector2(-0.15, -0.22), Vector2(-0.15, 0.22), Vector2(-0.6, 0.0)]:
		var d := p.distance_to(c)
		if d <= 0.13:
			col = Color(1, 1, 1) if d < 0.09 else dark
	return col


## Bolt thrower (scorpion) from above, shooting along +x: stock and slider,
## two torsion springs, bow arms swept back, a bolt in the groove, three legs.
static func _bolt_thrower_pixel(p: Vector2) -> Color:
	var col := Color(0, 0, 0, 0)
	var wood := Color(0.62, 0.62, 0.62)
	var dark := Color(0.2, 0.2, 0.2)
	var metal := Color(0.95, 0.95, 0.95)
	for leg in [Vector2(-1.1, -0.75), Vector2(-1.1, 0.75), Vector2(0.9, 0.0)]:
		if _seg_dist(p, Vector2(-0.2, 0.0), leg) < 0.05:
			col = dark
	if p.x >= -1.0 and p.x <= 1.05 and absf(p.y) <= 0.13:
		col = wood if absf(p.y) < 0.09 else dark
	for sgn in [-1.0, 1.0]:
		var spring := Vector2(0.45, 0.28 * sgn)
		if Vector2((p.x - spring.x) / 0.16, (p.y - spring.y) / 0.13).length() <= 1.0:
			col = dark
		if _seg_dist(p, spring, Vector2(0.15, 0.95 * sgn)) < 0.055:
			col = wood
	if _seg_dist(p, Vector2(0.15, -0.95), Vector2(-0.55, 0.0)) < 0.018 \
			or _seg_dist(p, Vector2(0.15, 0.95), Vector2(-0.55, 0.0)) < 0.018:
		col = Color(0.85, 0.85, 0.85)
	if _seg_dist(p, Vector2(-0.5, 0.0), Vector2(1.3, 0.0)) < 0.035:
		col = metal if p.x > 1.1 else Color(0.8, 0.8, 0.8)
	return col


## Stone thrower (onager) from above, throwing along +x: a long low frame,
## the throwing arm lying back in it with the sling and a stone, the
## buffer beam across the front and the winch at the back.
static func _stone_thrower_pixel(p: Vector2) -> Color:
	var col := Color(0, 0, 0, 0)
	var wood := Color(0.6, 0.6, 0.6)
	var dark := Color(0.2, 0.2, 0.2)
	for sgn in [-1.0, 1.0]:
		if p.x >= -1.5 and p.x <= 1.55 and absf(p.y - 0.72 * sgn) <= 0.13:
			col = wood if absf(p.y - 0.72 * sgn) < 0.09 else dark
	for bx in [-1.4, 0.0, 1.45]:
		if absf(p.x - bx) <= 0.12 and absf(p.y) <= 0.85:
			col = wood if absf(p.x - bx) < 0.08 else dark
	# Buffer beam (padded) across the front uprights.
	if absf(p.x - 0.75) <= 0.16 and absf(p.y) <= 0.95:
		col = Color(0.75, 0.75, 0.75) if absf(p.x - 0.75) < 0.11 else dark
	# Throwing arm lying back, sling and stone at its end.
	if _seg_dist(p, Vector2(0.55, 0.0), Vector2(-1.2, 0.0)) < 0.08:
		col = Color(0.82, 0.82, 0.82)
	if p.distance_to(Vector2(-1.35, 0.0)) <= 0.2:
		col = Color(0.45, 0.45, 0.45) if p.distance_to(Vector2(-1.35, 0.0)) < 0.16 else dark
	# Torsion bundle and winch drum.
	if Vector2(p.x / 0.2, p.y / 0.45).length() <= 1.0:
		col = dark
	if absf(p.x + 1.4) <= 0.1 and absf(p.y) <= 0.6:
		col = dark
	return col
