extends Node2D
## The settlement's walls, towers and gates on the battle map, drawn from the battle kit
## (tools/battlekit, atlases in assets/battlekit, table in game/battlekit_atlas.gd). View only:
## nothing here touches the sim; it reads the layout (sim.map_info["city"], metres) and the gates'
## state each tick.
##
## High: one MultiMesh (one draw call), every wall segment / tower / gate a quad with its piece of the
## atlas; game/battlekit.gdshader lights it (NW key, the piece's normal turned by the instance angle)
## and tints it by the founding culture. A baked cast shadow + AO layer under it
## (game/battlekit_shadow.gd). Low / CPU path (Graphics Low): the same instances drawn with
## draw_texture_rect_region from the 4 px/m pre-lit atlas, tinted by modulate, no shadow layer, no
## shader at all.
##
## Pieces: walls laid along each edge of the wall polygon, tiled to its length (x scale <= ~25 %), the
## variant matching the sim's (thickness, parapet) so the walkway sits where the men stand; round /
## square (or timber) towers at the sim's tower list (the gate towers are in it); a gate piece
## (closed / open / broken) over the wall at each gate, widths from the sim.

const Atlas := preload("res://game/battlekit_atlas.gd")
const Shadow := preload("res://game/battlekit_shadow.gd")
const Quality := preload("res://game/quality.gd")
const BattleLook := preload("res://game/battle_look.gd")
const MapGen := preload("res://sim/mapgen.gd")
const CData := preload("res://campaign/cdata.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const SHADER := preload("res://game/battlekit.gdshader")
## Block 2 (landmark and civic pieces, "lm_*" / "cv_*"; atlas2_*; tools/battlekit/spec_pieces.py). Used only by
## draw_piece for now; its texture is loaded on the first call.
const Atlas2 := preload("res://game/battlekit_atlas2.gd")
const FortTraces := preload("res://sim/fort_traces.gd")
const CityDraw := preload("res://game/city_draw.gd")
## The mitred wall strips (tools/battlekit/pack_strips.py): one texture per strip, repeated along the wall.
const Strips := preload("res://game/battlekit_strips.gd")
const SHADER_STRIP := preload("res://game/battlekit_strip.gdshader")
const BoardView := preload("res://game/board_view.gd")
const KitOb := preload("res://game/kit_ob.gd")
const Fort3D := preload("res://game/fort3d.gd")
const Town3D := preload("res://game/town3d.gd")
## The oblique view (tabletop pass 3, game/board_view.gd): every piece stands upright at its place (the oblique kit
## sheet, game/kit_ob.gd, when present: each piece rendered once at 40 degrees, its anchor on the ground at the
## footprint's centre; else the top-down piece stood up with its lower edge at the footprint's centre), the walls of
## the strip rings built as geometry from the ring's mitred outline (_ob_walls: per stretch of at most WALL_SEG metres
## the outer face with its merlons, the walk, the merlons' tops and inner faces, the step down to the inner rampart, the
## rampart's top and inner face, end caps where the ring is cut by a gate, a tower or a breach; every row exactly its
## edge, mitred at the corners), and all of it in one MultiMesh sorted by nearness (farther first; within a stretch the
## faces turned away, then the tops lowest first, then the faces toward the camera), so a nearer house hides a farther
## one. The soldiers behind a piece are drawn as ghosts (game/kit_occluder.gd, soldiers.gdshaderinc); a stretch
## that hides men close behind it fades when the camera is close (ob_fade_update).
const WALL_ROW := 400           # a wall row's custom.x: WALL_ROW + kind + 8 x height (dm), above the kit sheet's codes (KitOb.BASE
                                # + KitOb.MAX) and exact in the half floats the compatibility renderer keeps a MultiMesh's custom
                                # data in (below 2048); the culture is the kit's
const WALL_SEG := 8.0
const MITRE_MAX := 2.5          # a mitre longer than this many wall thicknesses is bevelled instead
const DRUM_SIDES := 20            # a trace fort's corner tower in the oblique view (_ob_drum): faces round
const DRUM_MERLON_T := 1.0        # its parapet's thickness (m)
## The West's forts in the 3D view (docs/design/art_pipeline.md "The West's forts: the Spanish look"): the batter, the cordon, the
## parapet with its embrasures (view only: the sim's solids are the same). Row flags in custom.w (battlekit3d.gdshaderinc): a SLOPE row
## (8 + (drop + 6) x 2: a top whose height falls DROP metres from its first line to its second), a CAP row (a face cut to a triangle).
const FORT_BATTER := 1.2          # the wall's foot stands this far out from its face (a talus) ...
const FORT_BATTER_UP := 0.55      # ... up to this share of the walk's height
const FORT_CORDON_OUT := 0.2      # the cordon's depth proud of the face; its height 0.4 m (a half round), centred on the walk
const FORT_SILL := 0.55           # an embrasure's sill above the walk
const FORT_SPLAY := 0.3           # the parapet's top falls this much toward the field
const FORT_EMB_IN := 1.0          # an embrasure's width at the parapet's inner side, ...
const FORT_EMB_OUT := 1.6         # ... at the outer face
const FORT_EMB_GAP := 5.0         # the spacing of embrasures on a straight stretch (4.5 to 5.5)
const FORT_EDGE_CLEAR := 1.5      # none within this of a corner, a gate or a stair
const FORT_GARITA_MAX := 8
const FORT_SLOPE := 8.0
const FORT_CAP := 40.0
const MERLON_H := 1.2           # the merlons above the walk (tools/battlekit b_wall_sim); a palisade's stake tips: STAKE_TIP
const STAKE_TIP := 0.8
const RAMP_DROP := 1.1          # the inner rampart below the walk
const WALK_W := 4.0             # MapGen.WALK_W
## The timber stockade (a palisade ring, docs/design/art_pipeline.md "The timber stockade"): a row of upright logs
## STAKE_W thick on the band's outer edge, a plank fighting platform behind it at the walk's height on posts (open
## underneath), a rail along its inner edge, plank stairs at the sim's stair points, the inner band open ground. The
## same row kinds carry other meanings when the timber flag is on (battlekit.gdshader ob_timber_col):
## WK_OUT the stakes' outer face, WK_MERLON their inner face, WK_STEP a post row under the platform (posts every
## POST_STEP, braces, the joist at its top), WK_IN the rail on the platform's inner edge, WK_CAP an end (wood),
## WK_WALK the plank platform, WK_MTOP a stair (a top sloping from the ground at A up to the platform at B), WK_RAMP
## a fence (a face: posts and two rails; the garden plots round the native lesson's village).
const STAKE_W := 0.5
const RAIL_H := 1.0             # the platform's rail above its planks
const FENCE_H := 1.2
const STAIR_W := 1.6            # a stair's width (across the wall) and half its run along it
const STAIR_RUN := 1.8
const POST_STEP := 2.5          # battlekit.gdshader POST_STEP
## Wall row kinds (battlekit.gdshader): faces (a vertical quad on a ground edge) then tops (a quad between two lines).
enum {WK_OUT, WK_MERLON, WK_STEP, WK_IN, WK_CAP, WK_WALK, WK_MTOP, WK_RAMP}
## A stone stair's rows (_ob_stone_flight) carry this in custom.w, where a stretch's fade goes (stairs never fade).
const STAIR_ROW := 2.0
## A gate piece's or a square tower's rows (the oblique view, _ob_gate_rows / _ob_sqtower) carry GATE_ROW + the flash
## (0 .. 1) in custom.w (the stone, or the ring's timber), DOOR_ROW + the flash for a door's planks and the passage
## floor (battlekit.gdshader ob_door_col): built as mesh in the gate's own frame, so they follow the wall's angle.
## A gate or a square tower within this many 1/1024 turns of the axes (1.4 degrees) keeps the oblique kit sheet's sprite
## (which only stands square to the camera: the plans' straight stretches are unchanged); any other angle is rows.
## ALL_MESH: every one is rows (one look in every town).
const AXIS_TOL := 4
const ALL_MESH := false
const GATE_ROW := 3.0
const DOOR_ROW := 5.0
const GATE_JAMB := 1.4          # the jamb piers' width beside the opening (tools/battlekit b_gate_arch)
const GATE_DECK := 3.0          # the inner deck's depth
const GATE_DOOR_V := 1.6        # the door leaves' place in from the outer face
const FADE_ZOOM := 1.5          # the camera's zoom past which a stretch hiding men behind it fades
const FADE_BEHIND := 10.0       # metres behind the wall
const FADE_FRAMES := 6
## Loaded when needed (the script checkers' scratch project has no assets/).
var TEX_ALB: Texture2D
var TEX_NRM: Texture2D
var TEX_LOW: Texture2D
var TEX_S_ALB: Texture2D
var TEX_S_NRM: Texture2D
var TEX_S_LOW: Texture2D

const WALL_LEN := 16.0          # a wall piece's length (stone); a palisade piece is PAL_LEN
const PAL_LEN := 12.0
const WALL_H := [5, 5, 7, 9]    # MapGen.WALL_H by wall level
const WALL_VARIANTS := [[8, 2, "wall_8_2"], [10, 2, "wall_10_2"], [12, 2, "wall_12_2"], [12, 4, "wall_12_4"],
	[14, 4, "wall_14_4"]]
const PAL_VARIANTS := [[8, "pal_8"], [10, "pal_10"], [12, "pal_12"]]
## Stone tint by culture: Latin, Greek, Punic, Celtic, Spanish colonial, native, spare, spare.
## (6 and 7: the West towns' painted houses, phase W: ochre walls under dark red tiles, pale blue walls
## under terracotta.)
const STONE_TINT: Array[Vector3] = [Vector3(1.0, 0.98, 0.95), Vector3(1.06, 1.0, 0.9), Vector3(1.12, 1.05, 0.92),
	Vector3(0.92, 0.95, 0.9), Vector3(1.1, 0.98, 0.84), Vector3(0.98, 0.86, 0.7), Vector3(1.08, 1.0, 0.88), Vector3(1.02, 1.0, 0.96)]
const PAL_R: Array[Vector3] = [Vector3(0.78, 0.34, 0.22), Vector3(0.86, 0.70, 0.54), Vector3(0.90, 0.88, 0.82),
	Vector3(0.70, 0.58, 0.36), Vector3(0.84, 0.48, 0.28), Vector3(0.62, 0.48, 0.36), Vector3(0.64, 0.28, 0.20), Vector3(0.82, 0.46, 0.30)]
const PAL_G: Array[Vector3] = [Vector3(0.90, 0.83, 0.68), Vector3(0.92, 0.9, 0.82), Vector3(0.95, 0.93, 0.86),
	Vector3(0.80, 0.72, 0.58), Vector3(0.95, 0.92, 0.82), Vector3(0.78, 0.60, 0.42), Vector3(0.96, 0.82, 0.52), Vector3(0.78, 0.87, 0.92)]
const PAL_B: Array[Vector3] = [Vector3(0.70, 0.18, 0.16), Vector3(0.25, 0.35, 0.65), Vector3(0.45, 0.30, 0.55),
	Vector3(0.25, 0.35, 0.65), Vector3(0.88, 0.68, 0.20), Vector3(0.20, 0.55, 0.55), Vector3(0.18, 0.52, 0.52), Vector3(0.74, 0.22, 0.18)]
## West town pieces by building kind (MapGen.B_*; phase W), their street front up.
const WEST_PIECE := {MapGen.B_TAVERN: "tavern", MapGen.B_SHOP: "shop", MapGen.B_STORE: "store",
	MapGen.B_WAREHOUSE: "warehouse", MapGen.B_CHANDLER: "chandler", MapGen.B_GOVERNOR: "governor",
	MapGen.B_SHACK: "shack", MapGen.B_LEANTO: "leanto", MapGen.B_MAGAZINE: "magazine"}
const PROP_PIECE := ["barrels", "crates", "cart", "well"]

## The height (dm) the men of a held building stand at as the oblique view draws its piece: the roof deck of a flat-roofed piece,
## by the building's index in the layout (the sim's own ob_z is a per-building number that does not follow the piece's drawn
## height, up to 1.7 m off on a flat roof), times the instance's scale (the 3D mesh scales its height by it). A building not in it:
## the sim's ob_z (game/soldier_layer.gd _stand_dm).
const DECK_DM := {"house_flat_s": 32, "house_flat_m": 35, "shop": 38, "governor": 70}
static var held_dm := {}

static var _tex2_low: Texture2D
static var _name_idx2 := {}

var sim
var lay: Dictionary = {}
var k := 10.0                       # px per metre
var low := false
var shadows_on := true
var culture := 0
var cul_override := -1              # --kit-culture=N: every building in that culture (testing)
var build_ms := 0.0
var shadow_ms := 0.0

# Instances (parallel arrays).
var i_piece := PackedInt32Array()
var i_pos := PackedVector2Array()   # metres
var i_e := PackedVector2Array()     # unit vector of the piece's right (image x) on the screen
var i_sx := PackedFloat32Array()
var i_sy := PackedFloat32Array()
var i_hs := PackedFloat32Array()    # height scale (shadows)
var i_gate := PackedInt32Array()    # gate index, or -1
var i_cul := PackedInt32Array()     # culture of the instance (palette)
var shadow_cell := 0.5              # metres per cell of the baked shadow
var tropic := false                 # palms and the Caribbean palette (pack "west")
var i_flash := PackedFloat32Array()
var i_bld := PackedInt32Array()     # the layout building the instance draws (-1 none; a wall tower t: -2 - t, 2026-11-07): hidden once it has fallen
var _marks: Dictionary = {}         # fort_marks()'s answer, kept
var _fort := false                  # the West fort's look in the rows (3D view, a stone West fort; Fort3D.look_on)
var _emb: Array = []                # the current edge's embrasures: [centre u (m along the outer line), outer line start, d, n]
var _drums: Array = []               # a trace fort's corner towers [x, y, r] (m): drum rows in the oblique view
var _drum_inst := {}                 # their sprite instances (the top view's): left out of the oblique sort
var _cur_bld := -1                  # (set while a building's pieces are added)
var i_stk := PackedInt32Array()     # the stake palisade record (a MapGen.B_STAKES building) the instance draws, else -1: hidden once it has fallen
var _cur_stk := -1                  # (set while a stake piece is added)
var _rub_seen := 0                  # sim.rub_n drawn (destruction: rubble, hidden houses)
var _rubble_cells := PackedInt32Array()
var _rubble_node: Node2D
var _gate_inst := PackedInt32Array()
var _gate_state := PackedInt32Array()
var _gate_hit := PackedInt32Array()
var ob_regate := false              # a gate changed state: the oblique rows again (refresh)
var _gate_rows: Array = []          # per gate: [first wall row, rows] of its mesh in the oblique view
var _sq_inst := {}                  # a stone square tower's instance -> [x, y, r, angle] (the oblique view builds it as rows)
var _timber := false
var wm_inst := {}                   # a wall tower drawn as a model (game/walls3d.gd): its instance -> true (no rows, no kit mesh)
var _wm_towers: Array = []          # those towers: [x, y, r, angle, key, the sim's tower (-1 none)]
var _mm: MultiMesh
var _mmi: MultiMeshInstance2D
var _mm_a: MultiMesh                # the instances before strip_at (_mm holds those from strip_at on)
var _mmi_a: MultiMeshInstance2D
var _strip_node: Node2D
var _low_node: Node2D
var _shadow: Node2D
var _name_idx := {}
var roofy := PackedByteArray()      # per atlas piece: 1 = a building (roof palette on Low)
## The wall strips (_wall_ring): triangles, three vertices each (metres), their UV (u tiles along the wall,
## v 0 outer edge .. 1 inner edge), the stretch's angle, and per triangle the stretch's origin / unit
## direction / tile step (the UV is affine in the position; the shadow bake reads it back that way).
var strip_name := ""                # "" = none (no walls)
var strip_at := 0                   # the walls stand over the instances before this index, under those after
var strip_hs := 1.0
var strip_vo := 0.0                 # metres from the wall's centre line (+ inward) of the texture's top / bottom edge
var strip_vi := 0.0
var s_vx := PackedVector2Array()
var s_uv := PackedVector2Array()
var s_rot := PackedFloat32Array()   # per triangle
var s_a := PackedVector2Array()     # per triangle
var s_d := PackedVector2Array()
var s_step := PackedFloat32Array()
# The oblique view.
var _rings: Array = []              # [polygon (PackedInt32Array, m), thickness m, height m] per wall ring
var _ob_slot := PackedInt32Array()  # instance -> its slot in the sorted MultiMesh (-1: none)
var _ob_order: Array = []           # the draw order: [kind (0 piece, 1 wall row), index] (the Low path)
var _ob_wall := PackedFloat32Array() # rows, 12 floats each (the walls' first, then the landmarks'), the MultiMesh layout
var _ob_wkey := PackedFloat32Array() # their sort keys
var _ob_nwall := 0                  # wall rows (the first _ob_nwall rows)
var _ob_wseg := PackedInt32Array()  # wall row -> its stretch
var _ob_wslot := PackedInt32Array() # wall row -> its slot in the sorted MultiMesh
var _ob_seg: Array = []             # per stretch: [centre line start, end (m), outward normal, thickness m, first row, rows]
var _seg_fade := PackedFloat32Array() # per stretch: its fade now (0 solid .. 1 faded)
var _seg_want := PackedByteArray()    # per stretch: 1 fading in
var _fade_live := PackedInt32Array()  # the stretches whose fade is moving
var _fade_frame := 0
var _fade_ms := 0
var _no_fade := "--no-wall-fade" in OS.get_cmdline_user_args()   # (testing: the ghosts alone)
var ob_mm: MultiMesh                # the sorted MultiMesh (game/kit_occluder.gd draws it again)
var ob_mat: ShaderMaterial          # its material (the occluder duplicates it)


func setup(p_sim, p_lay: Dictionary, p_k: float) -> void:
	held_dm.clear()
	sim = p_sim
	lay = p_lay
	k = p_k
	var t0 := Time.get_ticks_usec()
	_index_names()
	culture = clampi(int(lay.get("founder", lay.get("plan", 0))), 0, 7)
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--kit-culture="):
			culture = clampi(int(str(a).get_slice("=", 1)), 0, 7)
			cul_override = culture
	_timber = int(lay.get("palisade", 0)) != 0 or "--kit-palisade" in OS.get_cmdline_user_args()   # (testing: a timber ring)
	if MapGen.west_kit(lay):
		tropic = true
		_build_west()
	else:
		_build_houses()
	_build_instances()
	low = _want_low()
	_make_nodes()
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0


# ------------------------------------------------- landmark / civic pieces ----

## True when `piece` is a block 2 piece (Atlas2.NAMES: "lm_morro", "cv_cathedral", ...).
static func has_piece(piece: String) -> bool:
	_index2()
	return _name_idx2.has(piece)


static func _index2() -> void:
	if _name_idx2.is_empty():
		for q in Atlas2.NAMES.size():
			_name_idx2[Atlas2.NAMES[q]] = q


## A block 2 piece's footprint in metres: {"x0","y0","x1","y1"} in the piece frame (origin = the piece origin,
## y down on the screen, so the piece's front is y0), "h" its height as built, "w" / "d" the extent. {} if unknown.
static func piece_foot(piece: String) -> Dictionary:
	_index2()
	if not _name_idx2.has(piece):
		return {}
	var f: Array = Atlas2.FOOT[_name_idx2[piece]]
	return {"x0": f[0], "y0": f[1], "x1": f[2], "y1": f[3], "h": f[4], "w": f[2] - f[0], "d": f[3] - f[1]}


## A landmark fort piece's trace (the outer line of its rampart, bastion salients as vertices) in metres in
## the piece frame of piece_foot (front, with its gate, toward -y); empty for a piece without one. Data only:
## the sim's generated table (sim/fort_traces.gd, from the minis' geometry: tools/battlekit/fort_trace.py).
static func piece_trace(piece: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	var pn := "fort" if piece == "cv_fort" else piece.trim_prefix("lm_")
	var t: Dictionary = FortTraces.T.get(pn, {})
	var v: Array = t.get("v", [])
	for q in v.size() / 2:
		out.append(Vector2(float(int(v[q * 2])), float(int(v[q * 2 + 1]))) * 0.1)
	return out


## Draws a block 2 piece on `canvas` (any CanvasItem, inside its _draw) at pos_m metres, turned by yaw radians
## (0: the piece's front towards screen up; clockwise positive), multiplied by `tint`, at px_per_m screen px per
## metre (the battle map's k). Uses the pre-lit 4 px/m atlas (Roman palette), so it needs no shader and
## works on the Low path too; the shaded MultiMesh path comes with the map builder. Leaves the canvas
## transform reset to identity. Used by nothing yet.
static func draw_piece(canvas: CanvasItem, piece: String, pos_m: Vector2, yaw: float, tint := Color.WHITE,
		px_per_m := 10.0) -> void:
	_index2()
	if not _name_idx2.has(piece):
		return
	if _tex2_low == null:
		_tex2_low = load("res://assets/battlekit/atlas2_low.png")
	var p: int = _name_idx2[piece]
	var an: Array = Atlas2.ANCHOR[p]
	var r: Array = Atlas2.RECT[p]
	var e := Vector2(cos(yaw), sin(yaw))
	var dn := Vector2(-e.y, e.x)
	var w := float(an[2]) * px_per_m
	var h := float(an[3]) * px_per_m
	var o: Vector2 = (pos_m + e * float(an[0]) + dn * float(an[1])) * px_per_m
	var lowk: float = Atlas2.LOW_PPM / Atlas2.PPM
	canvas.draw_set_transform_matrix(Transform2D(e, dn, o))
	canvas.draw_texture_rect_region(_tex2_low, Rect2(-w * 0.5, -h * 0.5, w, h),
		Rect2(float(r[0]) * lowk, float(r[1]) * lowk, float(r[2]) * lowk, float(r[3]) * lowk), tint)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


# ------------------------------------------------------------ instances ----

func _add(piece: String, pos: Vector2, e: Vector2, sx: float, sy: float, hs: float, gate := -1, cul := -1) -> int:
	i_piece.append(_name_idx[piece])
	i_pos.append(pos)
	i_e.append(e)
	i_sx.append(sx)
	i_sy.append(sy)
	i_hs.append(hs)
	i_gate.append(gate)
	i_cul.append(culture if cul < 0 else cul)
	i_flash.append(0.0)
	i_bld.append(_cur_bld)
	i_stk.append(_cur_stk)
	if _cur_bld >= 0 and DECK_DM.has(piece):
		held_dm[_cur_bld] = roundi(float(DECK_DM[piece]) * sy)   # (the piece's deck scales with it: sy 0.63 to 1.22 in a West town)
	return i_piece.size() - 1


func _build_instances() -> void:
	if not lay.has("t"):
		return
	var t: float = lay["t"]
	var pp: int = int(lay["pp"])
	var walls := clampi(int(lay["walls"]), 0, 3)
	var hs := 1.0 if _timber else float(WALL_H[walls]) / 5.0
	if walls <= 0:
		return
	var west_fort := int(lay.get("west", 0)) != 0
	if west_fort:
		hs = float(int(lay.get("wall_h_m", 6))) / 5.0  # (slice 2c: the harbour fort's low walls)
	# Wall variant: the sim's (thickness, parapet), else the nearest.
	var wname := ""
	var wt := 10.0
	if _timber:
		var best := 1000.0
		for v in PAL_VARIANTS:
			if absf(float(v[0]) - t) < best:
				best = absf(float(v[0]) - t)
				wname = v[1]
				wt = float(v[0])
	else:
		var best2 := 1000.0
		for v in WALL_VARIANTS:
			var d := absf(float(v[0]) - t) * 10.0 + absf(float(v[1]) - pp)
			if d < best2:
				best2 = d
				wname = v[2]
				wt = float(v[0])
	# (A West town's outline is not a wall: only its fort's trace is, slice 2c.)
	var rings: Array = [] if west_fort else [lay["poly"]]
	var cit: Dictionary = lay.get("cit", {})
	if not cit.is_empty():
		rings.append(cit["poly"])
	strip_at = i_piece.size()
	strip_hs = hs
	strip_name = wname.replace("wall_", "ws_").replace("pal_", "ps_")
	for poly: PackedInt32Array in rings:
		_wall_ring(poly, t / wt)
		# (A stockade's platform at the sim's walk height, where its men are drawn.)
		_rings.append([poly, t, float(WALL_H[walls]) if _timber and not west_fort else hs * 5.0])
	if s_vx.is_empty():
		strip_name = ""
		strip_at = 0
	# Gates over the wall, then the towers over everything.
	_gate_inst.resize(0)
	_sq_inst.clear()
	wm_inst.clear()
	_wm_towers.clear()
	var gates: Array = lay["gates"]
	for g in gates.size():
		var gd: Dictionary = gates[g]
		var ang := float(int(gd["dir"])) * TAU / 1024.0
		var n := Vector2(cos(ang), sin(ang))
		var e := Vector2(-n.y, n.x)
		var hw := float(int(gd.get("hw", 4)))
		var st: int = sim.g_state[g] if g < sim.n_gates else BattleSim.GATE_CLOSED
		_gate_inst.append(_add(_gate_name(st), Vector2(gd["x"], gd["y"]), e, hw / 4.0, (t + 1.0) / 11.0, hs, g))
	_gate_state.resize(gates.size())
	_gate_hit.resize(gates.size())
	for g in gates.size():
		_gate_state[g] = sim.g_state[g] if g < sim.n_gates else BattleSim.GATE_CLOSED
		_gate_hit[g] = 0
	var q := 0
	for tw in lay["towers"]:
		q += 1
		_tower(tw, q, hs)
	_drums.clear()
	_drum_inst.clear()
	for tw in MapGen.fort_towers(lay.get("fort", {})):
		q += 1
		_drum_inst[i_piece.size()] = 1
		_drums.append([float(tw[0]), float(tw[1]), float(tw[2]), _sim_tower(tw)])
		_tower(tw, q, hs)
	var sea: Dictionary = lay.get("sea", {})
	if not sea.is_empty() and not (sea["gate"] as Array).is_empty():
		var g2: Array = sea["gate"]
		var ang2 := float(int(g2[2])) * TAU / 1024.0
		var n2 := Vector2(cos(ang2), sin(ang2))
		var e2 := Vector2(-n2.y, n2.x)
		for s in [-1.0, 1.0]:
			var tc: Vector2 = Vector2(g2[0], g2[1]) + e2 * (3.0 + t * 0.5) * s
			_tower([tc.x, tc.y, t * 0.5, 0, 0], q + 7, hs)


func _index_names() -> void:
	roofy.resize(Atlas.NAMES.size())
	for q in Atlas.NAMES.size():
		var n: String = Atlas.NAMES[q]
		_name_idx[n] = q
		roofy[q] = 1 if (n.begins_with("house_") or n.begins_with("hut_") or n in ["church", "temple", "stall", "longhouse",
			"tavern", "shop", "store", "warehouse", "chandler", "shack", "leanto", "governor", "magazine"]) else 0
	tropic = CData.pack == "west" or "--tropic" in OS.get_cmdline_user_args()


## A land-only kit (rocks and cliffs outside any settlement), a child of the land layer.
func setup_land(p_sim, p_k: float) -> void:
	sim = p_sim
	k = p_k
	shadow_cell = 1.0
	_index_names()
	var ld: Dictionary = sim.map_info.get("land", {})
	for r in ld.get("rocks", []):
		_rock(r)
	low = _want_low()
	_make_nodes()


static func _hf(a: int, b: int) -> float:
	var x := (a * 73856093) ^ (b * 19349663) ^ 0x5bd1e995
	x = (x ^ (x >> 13)) * 0x5bd1e995
	return float(((x ^ (x >> 15)) & 0x7FFFFFFF) % 10000) / 10000.0


## One outcrop [seed, height dm, x, y, r, ...]: a rock piece per boulder.
func _rock(r: Array) -> void:
	var sd := int(r[0])
	var hgt := float(int(r[1])) / 10.0
	for d in (r.size() - 2) / 3:
		var rad := float(int(r[4 + d * 3]))
		var pname := "rock_a" if rad < 2.6 else ("rock_b" if rad < 3.6 else "rock_c")
		var a := _hf(sd, d * 31) * TAU
		var p: int = _name_idx[pname]
		var s := rad * 2.3 / float((Atlas.ANCHOR[p] as Array)[2])
		_add(pname, Vector2(float(int(r[2 + d * 3])), float(int(r[3 + d * 3]))), Vector2(cos(a), sin(a)), s, s,
			clampf(hgt / 2.2, 0.5, 1.6))


## One cliff: pieces along its brow, each turned so its lower side faces downhill.
func _cliff(c: Dictionary) -> void:
	var pts: PackedInt32Array = c["p"]
	var dn: PackedInt32Array = c["dn"]
	var hh: PackedInt32Array = c["h"]
	var n := pts.size() / 2
	if n < 2:
		return
	var carry := 0.0
	for q in n - 1:
		var a := Vector2(pts[q * 2], pts[q * 2 + 1]) / 100.0
		var b := Vector2(pts[q * 2 + 2], pts[q * 2 + 3]) / 100.0
		var l := a.distance_to(b)
		var t := carry
		while t < l:
			var pos := a.lerp(b, t / maxf(l, 0.01))
			var ang := float(dn[q]) / 1024.0 * TAU
			var nrm := Vector2(cos(ang), sin(ang))
			var e := Vector2(nrm.y, -nrm.x)
			var face := float(hh[q]) / 10.0
			var sy := clampf(face / 4.4, 0.7, 1.5)
			var jv := _hf(int(pos.x * 3.0), int(pos.y * 3.0))
			_add("cliff_m", pos + nrm * (0.3 + jv * 0.8), e if jv > 0.5 else -e, 0.58 + jv * 0.12, sy * (0.92 + jv * 0.2), sy)
			t += 6.5
		carry = t - l


func _build_houses() -> void:
	if not lay.has("buildings"):
		return
	var bi := -1
	for b in lay["buildings"]:
		bi += 1
		_cur_bld = bi
		var a: Array = b
		var kind: int = a[4]
		if kind == MapGen.B_PIECE:
			continue  # (a town plan's landmark: drawn as its piece, game/city_draw.gd draw_pieces)
		var style := clampi(int(a[5]) if a.size() > 5 else 0, 0, 5)
		if cul_override >= 0:
			style = cul_override
		var shape := int(a[6]) if a.size() > 6 else MapGen.SH_RECT
		var h := (int(a[0]) * 73 + int(a[1]) * 151) % 100
		var pos := Vector2.ZERO
		var e := Vector2(1, 0)
		var fw := 0.0
		var fh := 0.0
		if shape == MapGen.SH_ROUND:
			pos = Vector2(float(int(a[7])), float(int(a[8])))
			fw = float(int(a[9])) * 2.0
			fh = fw
			var ar := float(h) * 0.0628
			e = Vector2(cos(ar), sin(ar))
		elif shape == MapGen.SH_QUAD:
			var q0 := Vector2(float(int(a[7])), float(int(a[8])))
			var q1 := Vector2(float(int(a[9])), float(int(a[10])))
			var q2 := Vector2(float(int(a[11])), float(int(a[12])))
			var q3 := Vector2(float(int(a[13])), float(int(a[14])))
			pos = (q0 + q1 + q2 + q3) * 0.25
			fw = q0.distance_to(q1)
			fh = q1.distance_to(q2)
			e = (q1 - q0).normalized()
			if fh > fw:
				var tmp := fw
				fw = fh
				fh = tmp
				e = Vector2(-e.y, e.x)
		else:
			pos = Vector2(float(int(a[0]) + int(a[2])), float(int(a[1]) + int(a[3]))) * 0.5
			fw = float(int(a[2]) - int(a[0]))
			fh = float(int(a[3]) - int(a[1]))
			if fh > fw:
				var tmp2 := fw
				fw = fh
				fh = tmp2
				e = Vector2(0, 1)
		if h % 2 == 0:
			e = -e
		if kind == MapGen.B_MARKET:
			_stalls(pos, e, fw, fh, style)
			continue
		var pname := _house_piece(kind, style, shape, fw, fh, h)
		var an: Array = Atlas.ANCHOR[_name_idx[pname]]
		var sx := (fw + 0.8) / float(an[2])
		var sy := (fh + 0.8) / float(an[3])
		if shape == MapGen.SH_ROUND:
			sx = (fw + 0.6) / float(an[2])
			sy = sx
		_add(pname, pos, e, sx, sy, 1.0, -1, style)
	_cur_bld = -1
	# The agora: a well for the fountain, a few stalls at its corners.
	var ag: Array = lay.get("agora", lay.get("plaza", []))
	if ag.size() >= 3:
		var ac := Vector2(float(int(ag[0])), float(int(ag[1])))
		var hs2 := float(int(ag[2]))
		_add("well", ac, Vector2(1, 0), 0.75, 0.75, 1.0, -1, culture)
		if hs2 >= 9.0:
			for q in 4:
				var sg := Vector2(1.0 if q % 2 == 0 else -1.0, 1.0 if q < 2 else -1.0)
				_add("stall", ac + sg * hs2 * 0.72, Vector2(1, 0) if q % 2 == 0 else Vector2(-1, 0), 0.9, 0.9, 1.0, -1, culture)


## A West open town (phase W): every building by its kind, turned so its street front is the piece's
## outer side (records from sim/mapgen.gd _w_put: corners front-left, front-right, back-right,
## back-left); houses in the founder's manner (Spanish flat roofs and hips, English, French and Dutch
## gables) and painted by a hash of their place; the harbour fort, the stake palisade, yard walls,
## goods in the streets, the jetties.
func _build_west() -> void:
	var founder := clampi(int(lay.get("founder", 0)), 0, 7)
	var wring := int(lay.get("wring", 0)) != 0
	var bi := -1
	for b in lay.get("buildings", []):
		bi += 1
		_cur_bld = bi
		var a: Array = b
		var kind: int = a[4]
		if kind == MapGen.B_FORT or kind == MapGen.B_PIECE or (a.size() > 17 and int(a[17]) == 1):
			continue  # (a town plan's landmarks are drawn as their pieces: game/city_draw.gd draw_pieces)
		var h := absi(int(a[0]) * 73 + int(a[1]) * 151) % 100
		var q0 := Vector2(float(int(a[7])), float(int(a[8])))
		var q1 := Vector2(float(int(a[9])), float(int(a[10])))
		var q3 := Vector2(float(int(a[13])), float(int(a[14])))
		var q2 := Vector2(float(int(a[11])), float(int(a[12])))
		var pos := (q0 + q1 + q2 + q3) * 0.25
		var fw := q0.distance_to(q1)
		var fh := q0.distance_to(q3)
		var n := (q3 - q0).normalized()
		var e := Vector2(n.y, -n.x)    # (image down into the lot: the front, image up, on the street)
		if kind == MapGen.B_STAKES:
			continue  # (_west_stakes: the palisade as smooth runs)
		if kind == MapGen.B_MARKET:
			_stalls(pos, e, fw, fh, W_CUL)
			continue
		var cul := W_CUL if h < 40 else (6 if h < 72 else 7)
		var pname := ""
		if WEST_PIECE.has(kind):
			pname = WEST_PIECE[kind]
		elif kind == MapGen.B_TEMPLE:
			pname = "church"
			cul = W_CUL
		elif kind == MapGen.B_BARRACKS:
			pname = "warehouse"  # (a stone block under a tiled roof: the guardhouse, the fort's barracks)
		else:
			var ratio := maxf(fw, fh) / maxf(minf(fw, fh), 0.1)
			if founder == MapGen.CUL_LATIN and h % 2 == 0:
				pname = "house_flat_s" if fw < 9.5 and fh < 8.0 else "house_flat_m"
			elif ratio < 1.14 or (wring and founder == MapGen.CUL_LATIN):
				# (The native lesson's Spanish village: flat roofs and hips, no gables.)
				pname = "house_hip_s" if fw < 9.0 else "house_hip_m"
			elif ratio < 1.5:
				pname = "house_gable_s" if fw < 9.5 else "house_gable_m"
			else:
				pname = "house_gable_l"
		var an: Array = Atlas.ANCHOR[_name_idx[pname]]
		var sx := (fw + 0.6) / float(an[2])
		var sy := (fh + 0.6) / float(an[3])
		if pname == "church" or pname.begins_with("house_"):
			# (Pieces without a street front: laid along their long side.)
			if fh > fw:
				e = n
				sx = (fh + 0.6) / float(an[2])
				sy = (fw + 0.6) / float(an[3])
			if h % 2 == 0 and not (wring and pname == "church" and fh > fw):
				e = -e   # (the lesson's chapel keeps its bell tower, the piece's -x end, on the plaza)
		if wring and (pname == "shack" or pname == "leanto"):
			cul += 8   # (palm thatch: battlekit.gdshader; the Low path darkens them)
		_add(pname, pos, e, sx, sy, 1.0, -1, cul)
	_cur_bld = -1
	_west_fort()
	_west_stakes()
	for pr in lay.get("props", []):
		var p2: Array = pr
		var kd := clampi(int(p2[0]), 0, PROP_PIECE.size() - 1)
		var ang := float(int(p2[3])) * TAU / 1024.0
		var sc := 0.9 if kd != MapGen.P_CART else 0.95
		# (A cart's shafts run along the street: its long side is the image's vertical.)
		var pe := Vector2(sin(ang), -cos(ang)) if kd == MapGen.P_CART else Vector2(cos(ang), sin(ang))
		_add(PROP_PIECE[kd], Vector2(float(int(p2[1])), float(int(p2[2]))), pe, sc, sc, 1.0, -1, W_CUL)
	for lw in lay.get("lowwalls", []):
		var w2: Array = lw
		var la := Vector2(float(int(w2[0])), float(int(w2[1])))
		var lb := Vector2(float(int(w2[2])), float(int(w2[3])))
		var ll := la.distance_to(lb)
		if ll < 0.5:
			continue
		var cnt2 := maxi(roundi(ll / 8.0), 1)
		for q in cnt2:
			_add("lowwall", la.lerp(lb, (q + 0.5) / cnt2), (lb - la) / ll, (ll / cnt2 + 0.6) / 8.0, 1.0, 1.0, -1, W_CUL)
	var sea: Dictionary = lay.get("sea", {})
	for pq in sea.get("piers", []):
		var pp: PackedInt32Array = pq
		var p0 := Vector2(float(pp[0] + pp[2]) * 0.5, float(pp[1] + pp[3]) * 0.5)
		var p1 := Vector2(float(pp[4] + pp[6]) * 0.5, float(pp[5] + pp[7]) * 0.5)
		var pl := p0.distance_to(p1)
		var pw := Vector2(float(pp[0]), float(pp[1])).distance_to(Vector2(float(pp[2]), float(pp[3])))
		var cnt3 := maxi(roundi(pl / 12.0), 1)
		for q in cnt3:
			_add("pier", p0.lerp(p1, (q + 0.5) / cnt3), (p1 - p0) / maxf(pl, 0.1), pl / cnt3 / 12.0, pw / 4.4, 1.0, -1, W_CUL)
	# The plaza: its well and a few stalls (as the agora's).
	var ag: Array = lay.get("agora", lay.get("plaza", []))
	if ag.size() >= 3:
		var ac := Vector2(float(int(ag[0])), float(int(ag[1])))
		var hs2 := float(int(ag[2]))
		_add("well", ac, Vector2(1, 0), 0.85, 0.85, 1.0, -1, W_CUL)
		for q in 4:
			var sg := Vector2(1.0 if q % 2 == 0 else -1.0, 1.0 if q < 2 else -1.0)
			_add("stall", ac + sg * hs2 * 0.6, Vector2(1, 0) if q % 2 == 0 else Vector2(-1, 0), 0.9, 0.9, 1.0, -1, 6 + q % 2)


const W_CUL := 4   # the West towns' colonial palette (STONE_TINT / PAL_*)


## The stake palisade (walls 2): its records are stretches of one 2 m cell row each, stepping with
## the landward edge; drawn as a smooth line through their middles, run by run (a road's gap ends a
## run), the stakes' points outward (away from the town).
func _west_stakes() -> void:
	var recs: Array = []
	var bidx := {}   # record -> its index in the layout's buildings (the sim's ob_state index)
	var bi2 := -1
	for b in lay.get("buildings", []):
		bi2 += 1
		var a: Array = b
		if int(a[4]) == MapGen.B_STAKES:
			recs.append(a)
			bidx[a] = bi2
	if recs.is_empty():
		return
	recs.sort_custom(func(p, q): return int(p[0]) < int(q[0]))
	var cy := float(int(lay.get("cy", 0)))
	var runs: Array = []
	var cur: Array = []
	for r in recs:
		var a2: Array = r
		if not cur.is_empty() and int((cur[cur.size() - 1] as Array)[2]) < int(a2[0]):
			runs.append(cur)
			cur = []
		cur.append(a2)
	runs.append(cur)
	for run in runs:
		var pts := PackedVector2Array()
		var first: Array = run[0]
		var last: Array = run[run.size() - 1]
		pts.append(Vector2(float(int(first[0])), (float(int(first[1])) + float(int(first[3]))) * 0.5))
		for r2 in run:
			var a3: Array = r2
			pts.append(Vector2((float(int(a3[0])) + float(int(a3[2]))) * 0.5, (float(int(a3[1])) + float(int(a3[3]))) * 0.5))
		pts.append(Vector2(float(int(last[2])), (float(int(last[1])) + float(int(last[3]))) * 0.5))
		var o := Vector2(0, 1) if pts[0].y > cy else Vector2(0, -1)
		for q in pts.size() - 1:
			var a4 := pts[q]
			var b4 := pts[q + 1]
			var l := a4.distance_to(b4)
			if l < 0.3:
				continue
			var d := (b4 - a4) / l
			if d.dot(Vector2(-o.y, o.x)) < 0.0:
				d = -d   # (the piece's outer side, image up, away from the town)
			# (A segment joins two records' middles: each half is its own record's, so a record that falls takes only its own
			# stakes with it, `fallen`; the end segments are one record's.)
			var r0 := mini(q, run.size() - 1)
			var r1 := maxi(q - 1, 0)
			if q == 0 or q == pts.size() - 2:
				_cur_stk = int(bidx[run[0] if q == 0 else run[run.size() - 1]])
				_add("stakes", (a4 + b4) * 0.5, d, (l + 0.5) / 12.0, 1.0, 1.0, -1, W_CUL)
			else:
				var m4 := (a4 + b4) * 0.5
				_cur_stk = int(bidx[run[r1]])
				_add("stakes", (a4 + m4) * 0.5, d, (l * 0.5 + 0.25) / 12.0, 1.0, 1.0, -1, W_CUL)
				_cur_stk = int(bidx[run[r0]])
				_add("stakes", (m4 + b4) * 0.5, d, (l * 0.5 + 0.25) / 12.0, 1.0, 1.0, -1, W_CUL)
			_cur_stk = -1


## The harbour fort (lay "fort": centre, half side h, bastion half diagonal b, turn dir): a curtain
## along each side of its square between the bastions, a bastion at each corner pointing out along
## the diagonal, a keep and a flag in the middle. The sim's fort is solid (not garrisoned).
func _west_fort() -> void:
	var f: Dictionary = lay.get("fort", {})
	if f.is_empty() or not (lay.get("cit", {}) as Dictionary).is_empty():
		return  # (slice 2c: a fort with an inside is drawn as walls, _build_instances)
	var c := Vector2(float(int(f["x"])), float(int(f["y"])))
	var fh := float(int(f["h"]))
	var fb := float(int(f["b"]))
	var ang := float(int(f["dir"])) * TAU / 1024.0
	var ux := Vector2(cos(ang), sin(ang))
	var uy := Vector2(-ux.y, ux.x)
	var corners := [c - ux * fh - uy * fh, c + ux * fh - uy * fh, c + ux * fh + uy * fh, c - ux * fh + uy * fh]
	for q in 4:
		var a: Vector2 = corners[q]
		var b: Vector2 = corners[(q + 1) % 4]
		var mid := (a + b) * 0.5
		var o := (mid - c).normalized()
		var d := Vector2(-o.y, o.x)
		var run := a.distance_to(b) - fb * 1.4
		var cnt := maxi(roundi(run / WALL_LEN), 1)
		for q2 in cnt:
			var t := (q2 + 0.5) / cnt
			var p := a.lerp(b, 0.5) + (b - a).normalized() * (t - 0.5) * run
			_add("wall_10_2", p - o * 3.0, d, run / cnt / WALL_LEN, 1.0, 1.1, -1, W_CUL)
	for q in 4:
		var cp: Vector2 = corners[q]
		var o2 := (cp - c).normalized()
		# (The piece is 18 m wide, its tip 13 m out from its origin: scaled to the sim's diamond,
		# fb out from the corner, its base in the core.)
		var s2 := fb * 1.4 / 18.0
		_add("bastion", cp + o2 * (fb - 13.0 * s2), Vector2(-o2.y, o2.x), s2, s2, 1.0, -1, W_CUL)
	_add("house_flat_m", c, ux, fh * 0.9 / 11.0, fh * 0.7 / 8.0, 1.0, -1, W_CUL)


func _stalls(pos: Vector2, e: Vector2, fw: float, fh: float, style: int) -> void:
	var an: Array = Atlas.ANCHOR[_name_idx["stall"]]
	var nx := maxi(roundi(fw / 6.5), 1)
	var ny := maxi(roundi(fh / 6.5), 1)
	var dn := Vector2(-e.y, e.x)
	var cw := fw / nx
	var ch := fh / ny
	for j in ny:
		for i in nx:
			var u := (float(i) + 0.5 - float(nx) * 0.5) * cw
			var v := (float(j) + 0.5 - float(ny) * 0.5) * ch
			_add("stall", pos + e * u + dn * v, e, (cw + 0.3) / float(an[2]), (ch + 0.3) / float(an[3]), 1.0, -1, style)


func _house_piece(kind: int, style: int, shape: int, fw: float, fh: float, _h: int) -> String:
	if kind == MapGen.B_TEMPLE:
		if style == 4:
			return "church"
		if style == 3 or style == 5:
			return "longhouse"
		return "temple"
	if kind == MapGen.B_BARRACKS or kind == MapGen.B_STABLES or kind == MapGen.B_RANGE:
		return "longhouse"
	if kind == MapGen.B_WORKSHOP:
		return "house_gable_l"
	if shape == MapGen.SH_ROUND:
		return "hut_round"
	if style == 3 or style == 5:
		return "hut_thatch" if fw / maxf(fh, 0.1) < 1.9 else "longhouse"
	var ratio := fw / maxf(fh, 0.1)
	if style == 2:   # Punic: flat roofs with a parapet
		return "house_flat_s" if fw < 9.5 and fh < 8.0 else "house_flat_m"
	if ratio < 1.14:
		return "house_hip_s" if fw < 9.0 else "house_hip_m"
	if ratio < 1.45:
		return "house_gable_s" if fw < 9.5 else "house_gable_m"
	if ratio < 1.95:
		return "house_gable_l"
	return "longhouse"


func _gate_name(st: int) -> String:
	var c := "c"
	if st == BattleSim.GATE_OPEN:
		c = "o"
	elif st == BattleSim.GATE_BROKEN:
		c = "b"
	return ("pgate_" if _timber else "gate_") + c


## The layout's towers and a trace fort's corner towers (MapGen.fort_towers: the sim's round solids there, drawn
## as towers in place of the fort's piece, which is not drawn under its walls).
static func all_towers(p_lay: Dictionary) -> Array:
	var out: Array = (p_lay.get("towers", []) as Array).duplicate()
	out.append_array(MapGen.fort_towers(p_lay.get("fort", {})))
	return out


## The sim's tower (BattleSim.tw_*) under a layout tower's middle, -1 none (Towers that fall, 2026-11-07).
func _sim_tower(tw: Array) -> int:
	if sim == null or not ("tw_cell" in sim):
		return -1
	return sim.tw_at(int(tw[0]) * 1024 + 512, int(tw[1]) * 1024 + 512)


func _tower(tw: Array, q: int, hs: float) -> void:
	var r := float(tw[2])
	var pos := Vector2(float(tw[0]), float(tw[1]))
	var keep_bld := _cur_bld
	var st := _sim_tower(tw)
	if st >= 0:
		_cur_bld = -2 - st   # (the instance hides once the tower falls: fallen())
	_tower_add(tw, q, hs, r, pos)
	_cur_bld = keep_bld


## The wall models (game/walls3d.gd): the 3D view of a Rome-pack or native ring (not a West fort's, which is Fort3D's), a stone ring, the
## pack's models and not Graphics Low or `--no-walls3d`.
func _wm_on() -> bool:
	return BoardView.v3d and not _timber and int(lay.get("west", 0)) == 0 and culture <= 3 and CData.pack == "rome" and Town3D.walls_on()


## (A West-pack town's stone ring, a walls-3 Castrum plan on a Spanish town, keeps the old rows: Rome's period, not the West's.)
## The gate fronts are drawn: the same, and a palisade of any culture or pack (its one front).
func _wm_gates_on() -> bool:
	return BoardView.v3d and int(lay.get("west", 0)) == 0 and (_timber or (culture <= 3 and CData.pack == "rome")) and Town3D.walls_on()


## A stone tower's model key by the town's culture (square: Punic or Roman; round: Celtic or Greek).
func _wm_tower_key(sq: bool) -> String:
	if sq:
		return "tw_sq_pu" if culture == 2 else "tw_sq_ro"
	return "tw_rd_ce" if culture == 3 else "tw_rd_gr"


## The tower being added is drawn as a model: its instance is noted (the rows and the kit's mesh leave it out).
func _wm_note(pos: Vector2, r: float, ang: float, sq: bool, tw: Array) -> void:
	if not _wm_on():
		return
	wm_inst[i_piece.size()] = true
	_wm_towers.append([pos.x, pos.y, r, ang, _wm_tower_key(sq), _sim_tower(tw)])


## Where the wall models stand now (game/walls3d.gd): {"hm" the walk's height, "cul" the town's culture, "towers": [[x, y, r, yaw, key]]
## for every tower not fallen, "gates": [[x, y, nx, ny, hw, key]] for every gate not broken, on the wall's outer face}; empty when
## the models are off.
func wall_marks() -> Dictionary:
	if _rings.is_empty() or not _wm_gates_on():
		return {}
	var t: float = _rings[0][1]
	var res := {"hm": float(_rings[0][2]), "cul": culture, "towers": [], "gates": []}
	for w in _wm_towers:
		if int(w[5]) >= 0 and _tower_down(int(w[5])):
			continue
		(res["towers"] as Array).append([w[0], w[1], w[2], w[3], w[4]])
	var gates: Array = lay.get("gates", [])
	for g in gates.size():
		var st: int = sim.g_state[g] if g < sim.n_gates else BattleSim.GATE_CLOSED
		if st == BattleSim.GATE_BROKEN:
			continue
		var gd: Dictionary = gates[g]
		var ang := float(int(gd["dir"])) * TAU / 1024.0
		var n := Vector2(cos(ang), sin(ang))
		var o := Vector2(float(gd["x"]), float(gd["y"])) + n * t * 0.5
		var key: String = "gt_pal" if _timber else str(["gt_ro", "gt_gr", "gt_pu", "gt_ce"][culture])
		(res["gates"] as Array).append([o.x, o.y, n.x, n.y, float(int(gd.get("hw", 4))), key])
	return res


func _tower_add(tw: Array, q: int, hs: float, r: float, pos: Vector2) -> void:
	if _timber:
		var a := float((q * 37) % 100) * 0.0628
		_add("tower_timber", pos, Vector2(cos(a), sin(a)), r / 6.5, r / 6.5, hs)
	elif tw.size() > 3 and int(tw[3]) != 0:
		var ang := float(int(tw[4])) * TAU / 1024.0 if tw.size() > 4 else 0.0
		_sq_inst[i_piece.size()] = [pos.x, pos.y, r, ang]
		_wm_note(pos, r, ang, true, tw)
		_add("tower_sq", pos, Vector2(cos(ang), sin(ang)), r / 6.1, r / 6.1, hs)
	else:
		var a2 := float((q * 37) % 100) * 0.0628
		_wm_note(pos, r, a2, false, tw)
		_add("tower_round", pos, Vector2(cos(a2), sin(a2)), r / 6.4, r / 6.4, hs)


## One wall ring as a mitred strip (appended to the strip triangles): a quad per stretch along the
## polygon, the texture's tile repeating along it (the stretch's length cut to whole tiles), its outer
## edge `strip_vo` and inner edge `strip_vi` from the polygon line (scaled by `sy`, the sim's thickness over the
## variant's). At each vertex the outer edge runs to where the two neighbouring outer faces meet and the
## inner edge to where the inner faces meet (a mitre); a mitre longer than MITRE_MAX thicknesses is bevelled
## (the two faces' own end points, a triangle between them). No end caps: the ring is closed (a gate piece
## stands over the wall at a gate, a tower at a corner).
func _wall_ring(poly: PackedInt32Array, sy: float) -> void:
	var si := Strips.NAMES.find(strip_name)
	var info: Array = Strips.INFO[si]
	var tile := float(info[0])
	strip_vo = float(info[1]) * sy
	strip_vi = float(info[2]) * sy
	var thick := strip_vi - strip_vo
	# The vertices, close points merged; counter-clockwise (area > 0) so that the inside is on the left.
	var p := PackedVector2Array()
	for e in poly.size() / 2:
		var q := Vector2(poly[e * 2], poly[e * 2 + 1])
		if p.is_empty() or p[p.size() - 1].distance_to(q) >= 0.5:
			p.append(q)
	while p.size() > 1 and p[0].distance_to(p[p.size() - 1]) < 0.5:
		p.remove_at(p.size() - 1)
	var nv := p.size()
	if nv < 3:
		return
	var area := 0.0
	for e in nv:
		var e2 := (e + 1) % nv
		area += p[e].x * p[e2].y - p[e2].x * p[e].y
	if area <= 0.0:
		p.reverse()
	var dirs := PackedVector2Array()
	var nrms := PackedVector2Array()
	for e in nv:
		var dd := (p[(e + 1) % nv] - p[e]).normalized()
		dirs.append(dd)
		nrms.append(Vector2(-dd.y, dd.x))
	# Per vertex and side (0 outer, 1 inner): the end of the stretch before it, the start of the one after.
	var pe := PackedVector2Array()
	var ps := PackedVector2Array()
	var bev := PackedByteArray()
	pe.resize(nv * 2)
	ps.resize(nv * 2)
	bev.resize(nv * 2)
	for e in nv:
		var n0: Vector2 = nrms[(e + nv - 1) % nv]
		var n1: Vector2 = nrms[e]
		var den := 1.0 + n0.dot(n1)
		for side in 2:
			var v := strip_vo if side == 0 else strip_vi
			var m := (n0 + n1) / maxf(den, 0.0001)
			if den < 0.05 or m.length() * absf(v) > MITRE_MAX * thick:
				pe[e * 2 + side] = p[e] + n0 * v
				ps[e * 2 + side] = p[e] + n1 * v
				bev[e * 2 + side] = 1
			else:
				pe[e * 2 + side] = p[e] + m * v
				ps[e * 2 + side] = p[e] + m * v
	for e in nv:
		var e2 := (e + 1) % nv
		var l := p[e].distance_to(p[e2])
		var step := l / float(maxi(roundi(l / tile), 1))
		var q4 := [ps[e * 2], pe[e2 * 2], pe[e2 * 2 + 1], ps[e * 2 + 1]]
		_strip_tri([q4[0], q4[1], q4[2]], p[e], dirs[e], step)
		_strip_tri([q4[0], q4[2], q4[3]], p[e], dirs[e], step)
		# The bevel at the vertex e2 (the stretch e ends there, the stretch e2 starts): fill the wedge.
		var bo := bev[e2 * 2] != 0
		var bi := bev[e2 * 2 + 1] != 0
		if bo:
			_strip_tri([pe[e2 * 2], ps[e2 * 2], p[e2] if bi else pe[e2 * 2 + 1]], p[e], dirs[e], step)
		if bi:
			_strip_tri([pe[e2 * 2 + 1], ps[e2 * 2 + 1], p[e2] if bo else pe[e2 * 2]], p[e], dirs[e], step)


## One strip triangle: its UV from the stretch (origin a, unit direction d, tile step in metres).
func _strip_tri(v: Array, a: Vector2, d: Vector2, step: float) -> void:
	var n := Vector2(-d.y, d.x)
	for q in 3:
		var w: Vector2 = v[q]
		s_vx.append(w)
		s_uv.append(Vector2((w - a).dot(d) / step, ((w - a).dot(n) - strip_vo) / (strip_vi - strip_vo)))
	s_rot.append(d.angle())
	s_a.append(a)
	s_d.append(d)
	s_step.append(step)


## The strip as an ArrayMesh in px: `with_rot` puts the stretch's turn in the vertex colour (the shader's
## normal), else plain (the Low path's draw_mesh).
func _strip_mesh(with_rot: bool) -> ArrayMesh:
	var vx := PackedVector2Array()
	for q in s_vx.size():
		vx.append(s_vx[q] * k)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vx
	arr[Mesh.ARRAY_TEX_UV] = s_uv
	if with_rot:
		var cols := PackedColorArray()
		for q in s_rot.size():
			var c := Color(cos(s_rot[q]) * 0.5 + 0.5, sin(s_rot[q]) * 0.5 + 0.5, 0.0, 1.0)
			cols.append(c)
			cols.append(c)
			cols.append(c)
		arr[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


## The quad's transform in px for instance i drawn as piece p.
func _xform(i: int, p: int) -> Transform2D:
	var an: Array = Atlas.ANCHOR[p]
	var e: Vector2 = i_e[i]
	var dn := Vector2(-e.y, e.x)    # image down on the screen
	var sx := i_sx[i]
	var sy := i_sy[i]
	var o: Vector2 = (i_pos[i] + e * (float(an[0]) * sx) + dn * (float(an[1]) * sy)) * k
	return Transform2D(e * (float(an[2]) * sx * k), dn * (float(an[3]) * sy * k), o)


# ---------------------------------------------------------------- nodes ----

func _make_nodes() -> void:
	if low:
		if TEX_LOW == null:
			TEX_LOW = load("res://assets/battlekit/atlas_low.png")
	elif TEX_ALB == null:
		TEX_ALB = load("res://assets/battlekit/atlas_albedo.png")
		TEX_NRM = load("res://assets/battlekit/atlas_nrm.png")
	if strip_name != "":
		var base := "res://assets/battlekit/strips/" + strip_name
		if low:
			if TEX_S_LOW == null:
				TEX_S_LOW = load(base + "_low.png")
		elif TEX_S_ALB == null:
			TEX_S_ALB = load(base + "_albedo.png")
			TEX_S_NRM = load(base + "_nrm.png")
	for c in get_children():
		c.queue_free()
	_mmi = null
	_mmi_a = null
	_mm_a = null
	_strip_node = null
	_rubble_node = null
	_low_node = null
	_shadow = null
	shadow_ms = 0.0
	if not (lay.get("pieces", []) as Array).is_empty() and not (BoardView.oblique and KitOb.ok() and not low):
		# The town plan's landmark pieces (block 2): over the streets' ground, under the walls and houses. (The oblique
		# view with the kit sheet stands them up in the sorted MultiMesh instead: _ob_landmarks.)
		var pn := _PieceDraw.new()
		pn.kit = self
		add_child(pn)
		BoardView.lift_node(pn)
	if not BoardView.oblique and not fence_runs().is_empty():
		# The garden fences round the native lesson's plots (the oblique view stands them up as wall rows).
		var fn := _FenceDraw.new()
		fn.kit = self
		add_child(fn)
	if i_piece.is_empty() and (lay.get("pieces", []) as Array).is_empty():
		return
	if BoardView.oblique:
		_ob_sort()
	if low:
		_low_node = _LowDraw.new()
		_low_node.kit = self
		if strip_name != "":
			_low_node.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
			_low_node.strip_mesh = _strip_mesh(false)
		add_child(_low_node)
		return
	shadows_on = not ("--no-kit-shadow" in OS.get_cmdline_user_args()) and not BoardView.v3d   # (3D: the lamp casts them)
	if shadows_on:
		var t0 := Time.get_ticks_usec()
		_shadow = Shadow.new()
		_shadow.build(self)
		add_child(_shadow)
		shadow_ms = (Time.get_ticks_usec() - t0) / 1000.0
		if BoardView.oblique and _shadow._spr != null:
			var smul := ShaderMaterial.new()
			smul.shader = load("res://game/board_ground_mul.gdshader")
			BoardView.apply(smul)
			_shadow._spr.material = smul
			BoardView.cull_wide(_shadow._spr)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("albedo_tex", TEX_ALB)
	mat.set_shader_parameter("nrm_tex", TEX_NRM)
	var rects := PackedVector4Array()
	rects.resize(64)
	for p in Atlas.RECT.size():
		var r: Array = Atlas.RECT[p]
		rects[p] = Vector4(float(r[0]) / Atlas.ATLAS_W, float(r[1]) / Atlas.ATLAS_H, float(r[2]) / Atlas.ATLAS_W,
			float(r[3]) / Atlas.ATLAS_H)
	mat.set_shader_parameter("rects", rects)
	mat.set_shader_parameter("stone_tint", PackedVector3Array(STONE_TINT))
	mat.set_shader_parameter("pal_r", PackedVector3Array(PAL_R))
	mat.set_shader_parameter("pal_g", PackedVector3Array(PAL_G))
	mat.set_shader_parameter("pal_b", PackedVector3Array(PAL_B))
	BattleLook.apply(mat)
	if BoardView.oblique:
		_make_ob_nodes(mat)
		return
	# Draw order: the instances before the walls (houses), the wall strip, then the rest (gates, towers).
	if strip_at > 0:
		_mm_a = _make_mm(0, strip_at)
		_mmi_a = MultiMeshInstance2D.new()
		_mmi_a.multimesh = _mm_a
		_mmi_a.material = mat
		add_child(_mmi_a)
	if strip_name != "":
		var smat := ShaderMaterial.new()
		smat.shader = SHADER_STRIP
		smat.set_shader_parameter("albedo_tex", TEX_S_ALB)
		smat.set_shader_parameter("nrm_tex", TEX_S_NRM)
		smat.set_shader_parameter("culture_i", float(culture))
		smat.set_shader_parameter("stone_tint", PackedVector3Array(STONE_TINT))
		smat.set_shader_parameter("pal_r", PackedVector3Array(PAL_R))
		smat.set_shader_parameter("pal_g", PackedVector3Array(PAL_G))
		smat.set_shader_parameter("pal_b", PackedVector3Array(PAL_B))
		BattleLook.apply(smat)
		var sn := MeshInstance2D.new()
		sn.mesh = _strip_mesh(true)
		sn.material = smat
		_strip_node = sn
		add_child(sn)
	_rubble_node = _RubbleDraw.new()
	_rubble_node.kit = self
	add_child(_rubble_node)
	_mm = _make_mm(strip_at, i_piece.size())
	_mmi = MultiMeshInstance2D.new()
	_mmi.multimesh = _mm
	_mmi.material = mat
	add_child(_mmi)


# --------------------------------------------------------------- the oblique view ----

## The draw order (nearness, farther first) of the pieces and the wall rows; the wall rows built here.
func _ob_sort() -> void:
	_ob_walls()
	if KitOb.ok() and not low:
		_ob_landmarks()
	var items: Array = []
	var tw := 0.0
	if not _rings.is_empty():
		tw = float(_rings[0][1])
	for i in i_piece.size():
		if _drum_inst.has(i) and _ob_drums_on():
			continue   # (a fort's corner tower: a drum of rows at the walls' height, _ob_drum)
		if _ob_is_mesh(i):
			continue   # (a gate piece and a square tower off the axes: rows in their own frame, _ob_gate_rows / _ob_sqtower)
		# A tower or a gate stands out of the wall's line: sorted by its front (its nearest point), so the wall beside it
		# draws first and the wall in front of it after.
		var nm: String = Atlas.NAMES[i_piece[i]]
		var bump := 0.0
		if nm.begins_with("tower"):
			bump = i_sx[i] * 6.2 * 0.8 * k * BoardView.OBLIQUE_SIN
		elif i_gate[i] >= 0:
			bump = tw * 0.5 * k * BoardView.OBLIQUE_SIN
		items.append([BoardView.near_px(_ob_ground(i)) + bump, 0, i])
	for w in _ob_wkey.size():
		items.append([float(_ob_wkey[w]), 1, w])
	items.sort_custom(func(p, q): return float(p[0]) < float(q[0]) or (float(p[0]) == float(q[0]) and int(p[2]) < int(q[2])))
	_ob_order.clear()
	_ob_slot.resize(i_piece.size())
	_ob_slot.fill(-1)
	# (every row has its slot: the walls' first _ob_nwall rows and the landmarks' after them, so the 3D view can hide a
	# landmark's card where it draws the piece's mesh or model: view3d._hide_cards)
	_ob_wslot.resize(_ob_wkey.size())
	_ob_wslot.fill(-1)
	for it in items:
		if int(it[1]) == 0:
			_ob_slot[int(it[2])] = _ob_order.size()
		else:
			_ob_wslot[int(it[2])] = _ob_order.size()
		_ob_order.append([int(it[1]), int(it[2])])


## The ground point (world px) a piece stands on: the oblique kit's anchor is the footprint's centre; the stand-in's
## quad centre (the top-down image's) is stood up there.
func _ob_ground(i: int) -> Vector2:
	if _ob_sprite(i) >= 0:
		return i_pos[i] * k
	return _xform(i, i_piece[i]).origin


## Instance i's sprite in the oblique kit sheet (-1: none, the stand-in): the render of its piece whose yaw is nearest
## the instance's (0 / 180, and 90 / 270 for a piece whose footprint is not square: KitOb.index_yaw).
func _ob_sprite(i: int) -> int:
	if low and KitOb.low == null:
		return -1
	var yaw := rad_to_deg(atan2(-i_e[i].y, i_e[i].x))   # (i_e: the image right on the screen, y down)
	return KitOb.index_yaw(Atlas.NAMES[i_piece[i]], yaw)


## The town plan's landmark pieces (block 2) as wall-like rows of the sorted MultiMesh (the oblique kit sheet's sprites
## at their footprint's centre, the plan's scale), with their sort keys.
func _ob_landmarks() -> void:
	for pc in lay.get("pieces", []):
		var a: Array = pc
		if CityDraw.is_fort_piece(a):
			continue
		var nm := MapGen.tp_kit_name(MapGen.tp_name(int(a[0])))
		var yaw := float(int(a[3]) - 768) * TAU / 1024.0
		var q := KitOb.index(nm, cos(yaw) < 0.0)
		if q < 0:
			continue
		var sc := float(int(a[4])) / 1000.0
		_ob_lm.append([_ob_wall.size() / 12, nm, rad_to_deg(-yaw), Vector2(float(int(a[1])), float(int(a[2]))), yaw, sc])
		var e := Vector2(cos(yaw), sin(yaw))
		var dn := Vector2(-e.y, e.x)
		var c := Vector2(float(int(a[1])), float(int(a[2])))
		var f := piece_foot(nm)
		if not f.is_empty():
			c += (e * (float(f["x0"]) + float(f["x1"])) * 0.5 + dn * (float(f["y0"]) + float(f["y1"])) * 0.5) * sc
		_ob_row(c * k, Vector2(sc, 0.0), Vector2(0.0, sc), Color(KitOb.BASE + q, 0.0, float(culture), 0.0),
			BoardView.near_px(c * k))


## The walls as geometry (the oblique view): per wall ring its outline offset to four lines (+ inward from the centre
## line: the outer face, the merlons' inner edge, the walk's inner edge, the inner face), mitred at every vertex as the
## top view's strip is (_wall_ring; a mitre longer than MITRE_MAX thicknesses bevelled, the wedge filled), cut where a
## gate's opening, a tower or a breach (rubble cells) is, and every standing stretch of at most WALL_SEG metres
## emitted as rows (_ob_wseg_rows): each face exactly its edge between two lines' points, so adjacent faces meet with
## no gap and no overlap. The cross-section is the battle kit's (tools/battlekit b_wall_sim): the body to the walk's
## height, merlons MERLON_H above it on the outer edge, a 4 m walk, the inner rampart RAMP_DROP lower; a palisade the
## same with stakes for merlons. Rows carry world px and metres; battlekit.gdshader puts them on the board.
func _ob_walls() -> void:
	_fort = _fort_look()
	_emb.clear()
	_ob_wall.clear()
	_ob_wkey.clear()
	_ob_lm.clear()
	_ob_seg.clear()
	_ob_wseg.clear()
	_ob_nwall = 0
	var gates: Array = lay.get("gates", [])
	var towers: Array = all_towers(lay)
	var pp := clampf(float(int(lay.get("pp", 2))), 1.0, 4.0)
	var rub: PackedByteArray = sim.obs if sim != null and sim.rub_n > 0 else PackedByteArray()
	# (A stone wall's stairs: each flight stands in a notch cut in the inner rampart, _ob_stone_flight.)
	var flights: Array = [] if _timber else CityDraw.stair_flights(lay)
	for ring in _rings:
		var t: float = ring[1]
		var hm: float = ring[2]
		var p := _ring_pts(ring[0])
		var nv := p.size()
		if nv < 3:
			continue
		# (A stockade's second line is the stakes' inner face, not the parapet's: its platform starts there.)
		var offs := PackedFloat32Array([-t * 0.5, -t * 0.5 + (STAKE_W if _timber else pp),
			minf(-t * 0.5 + pp + WALK_W, t * 0.5 - 0.5), t * 0.5])
		if _fort:
			# (A West fort's two more lines, mitred like the rest: the batter's foot, and the cordon's front.)
			offs.append(-t * 0.5 - FORT_BATTER)
			offs.append(-t * 0.5 - FORT_CORDON_OUT)
		var nl := offs.size()
		var dirs := PackedVector2Array()
		var nrms := PackedVector2Array()
		for e in nv:
			var dd := (p[(e + 1) % nv] - p[e]).normalized()
			dirs.append(dd)
			nrms.append(Vector2(-dd.y, dd.x))   # inward
		# Per vertex and line: the end of the edge before it (pe), the start of the edge after it (ps); equal unless bevelled.
		var pe := PackedVector2Array()
		var ps := PackedVector2Array()
		pe.resize(nv * nl)
		ps.resize(nv * nl)
		var bev := PackedByteArray()
		bev.resize(nv)
		for e in nv:
			var n0: Vector2 = nrms[(e + nv - 1) % nv]
			var n1: Vector2 = nrms[e]
			var den := 1.0 + n0.dot(n1)
			var m := (n0 + n1) / maxf(den, 0.0001)
			for li in nl:
				var v := offs[li]
				if den < 0.05 or m.length() * absf(v) > MITRE_MAX * t:
					pe[e * nl + li] = p[e] + n0 * v
					ps[e * nl + li] = p[e] + n1 * v
					bev[e] = 1
				else:
					pe[e * nl + li] = p[e] + m * v
					ps[e * nl + li] = p[e] + m * v
		for e in nv:
			var e2 := (e + 1) % nv
			var l := p[e].distance_to(p[e2])
			if l < 0.3:
				continue
			var d: Vector2 = dirs[e]
			var n: Vector2 = nrms[e]
			# The cuts along the centre line: a gate's opening, a tower's body, a breach's rubble.
			var cuts: Array = []
			for gd in gates:
				var rg := Vector2(float(gd["x"]), float(gd["y"])) - p[e]
				var sg := rg.dot(d)
				var hw := float(int(gd.get("hw", 4)))
				if absf(rg.dot(n)) < t * 0.5 + 1.0 and sg > -hw and sg < l + hw:
					cuts.append([sg - hw, sg + hw])
			for tw in towers:
				var rt := Vector2(float(tw[0]), float(tw[1])) - p[e]
				var r := float(tw[2]) * 0.8
				var off := rt.dot(n)
				if absf(off) < r:
					var hc := sqrt(r * r - off * off)
					var st := rt.dot(d)
					if st + hc > 0.0 and st - hc < l:
						cuts.append([st - hc, st + hc])
			if sim != null and sim.harb.size() >= 6:
				# (The sea gate's water passage, amphibious units' only: the wall cut there, end caps either side.)
				var rh := Vector2(sim.harb[4], sim.harb[5]) / 1024.0 - p[e]
				var shw := float(MapGen.GATE_HW - 1)
				if absf(rh.dot(n)) < t * 0.5 + 2.0 and rh.dot(d) > -shw and rh.dot(d) < l + shw:
					cuts.append([rh.dot(d) - shw, rh.dot(d) + shw])
			if not rub.is_empty():
				var sq := 0.5
				var c0 := -1.0
				while sq < l:
					var w := p[e] + d * sq
					var cx := int(w.x / 2.0)
					var cy := int(w.y / 2.0)
					var isr: bool = cx >= 0 and cy >= 0 and cx < sim.ob_w and cy * sim.ob_w + cx < rub.size() \
						and rub[cy * sim.ob_w + cx] == MapGen.C_RUBBLE
					if isr and c0 < 0.0:
						c0 = sq - 0.5
					elif not isr and c0 >= 0.0:
						cuts.append([c0, sq - 0.5])
						c0 = -1.0
					sq += 1.0
				if c0 >= 0.0:
					cuts.append([c0, l + 1.0])
			cuts.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
			var stand: Array = []
			var s0 := 0.0
			for c in cuts:
				if float(c[0]) > s0 + 0.3:
					stand.append([s0, minf(float(c[0]), l)])
				s0 = maxf(s0, float(c[1]))
			if s0 < l - 0.3:
				stand.append([s0, l])
			# The stone stairs' notches along this edge: [from, to] (metres along it), the inner band cut away there.
			var notch: Array = []
			for f in flights:
				if not f[5]:
					continue
				var rf: Vector2 = (f[0] as Vector2) - p[e]
				var s_in := t * 0.5 + float(MapGen.RING_W) * 0.5 - float(f[2])   # (S's offset in from the wall's line)
				if (f[1] as Vector2).dot(n) > 0.9 and absf(rf.dot(n) - s_in) < 1.5 and rf.dot(d) > 0.0 and rf.dot(d) < l:
					notch.append([rf.dot(d) - CityDraw.FLIGHT_HW, rf.dot(d) + CityDraw.FLIGHT_HW])
			_emb.clear()
			if _fort:
				_fort_embrasures(ps[e * nl], pe[e2 * nl], d, n, l, stand, notch)
			for iv in stand:
				var a0: float = iv[0]
				var a1: float = iv[1]
				if a1 - a0 < 0.3:
					continue
				# Pieces [from, to, inner band standing].
				var subs: Array = [[a0, a1, true]]
				for nt in notch:
					var cut: Array = []
					for sbv in subs:
						var n0 := maxf(float(nt[0]), float(sbv[0]))
						var n1 := minf(float(nt[1]), float(sbv[1]))
						if not sbv[2] or n1 <= n0 + 0.05:
							cut.append(sbv)
							continue
						if n0 > float(sbv[0]) + 0.05:
							cut.append([sbv[0], n0, true])
						cut.append([n0, n1, false])
						if n1 < float(sbv[1]) - 0.05:
							cut.append([n1, sbv[1], true])
					subs = cut
				for si in subs.size():
					var s0b: float = subs[si][0]
					var s1b: float = subs[si][1]
					var inb: bool = subs[si][2]
					var ns := maxi(ceili((s1b - s0b) / WALL_SEG), 1)
					for q in ns:
						var sa := s0b + (s1b - s0b) * q / ns
						var sb := s0b + (s1b - s0b) * (q + 1) / ns
						var pa: Array = []
						var pb: Array = []
						for li in nl:
							var l0: Vector2 = ps[e * nl + li]
							var l1: Vector2 = pe[e2 * nl + li]
							if notch.is_empty():
								pa.append(l0.lerp(l1, sa / l))
								pb.append(l0.lerp(l1, sb / l))
							else:
								# (With a notch on the edge every line is cut square across at the same distance along
								# it, so the notch's sides and the flight meet: the mitred lines are not the centre
								# line's length. The edge's own ends keep their mitred points.)
								var x0 := (l0 - p[e]).dot(d)
								var x1 := maxf((l1 - p[e]).dot(d), x0 + 0.01)
								pa.append(l0 if sa <= 0.01 else l0.lerp(l1, clampf((sa - x0) / (x1 - x0), 0.0, 1.0)))
								pb.append(l1 if sb >= l - 0.01 else l0.lerp(l1, clampf((sb - x0) / (x1 - x0), 0.0, 1.0)))
						_ob_wseg_rows(pa, pb, t, hm, q == 0 and si == 0 and a0 > 0.01,
							q == ns - 1 and si == subs.size() - 1 and a1 < l - 0.01, inb,
							inb and q == 0 and si > 0 and not subs[si - 1][2],
							inb and q == ns - 1 and si < subs.size() - 1 and not subs[si + 1][2])
			# The bevel's wedge at the vertex e2 (when the wall stands on both sides of it).
			if bev[e2] != 0 and not stand.is_empty() and float(stand[stand.size() - 1][1]) >= l - 0.01:
				var wa: Array = []
				var wb: Array = []
				for li in nl:
					wa.append(pe[e2 * nl + li])
					wb.append(ps[e2 * nl + li])
				_emb.clear()
				_ob_wseg_rows(wa, wb, t, hm, false, false)
	_gate_rows.clear()
	if not _rings.is_empty():
		_ob_gate_rows(float(_rings[0][1]), float(_rings[0][2]))
		for q in _sq_inst:
			var sqt: Array = _sq_inst[q]
			if not _ob_is_mesh(q) or fallen(q) or wm_inst.has(q):
				continue
			_ob_sqtower(Vector2(float(sqt[0]), float(sqt[1])), float(sqt[2]), float(sqt[3]), float(_rings[0][2]))
	if not _rings.is_empty() and _ob_drums_on():
		for dr in _drums:
			if (dr as Array).size() > 3 and _tower_down(int(dr[3])):
				continue   # (fallen: its rubble is drawn instead)
			if _fort:
				_ob_drum_fort(Vector2(float(dr[0]), float(dr[1])), float(dr[2]), float(_rings[0][2]))
			else:
				_ob_drum(Vector2(float(dr[0]), float(dr[1])), float(dr[2]), float(_rings[0][2]))
	if not _rings.is_empty():
		_ob_stairs(float(_rings[0][2]))
		if _timber and int(lay.get("wring", 0)) != 0:
			_ob_fences()
	_ob_nwall = _ob_wkey.size()
	_seg_fade.resize(_ob_seg.size())
	_seg_fade.fill(0.0)
	_seg_want.resize(_ob_seg.size())
	_seg_want.fill(0)
	_fade_live.clear()


## The fort's corner towers as drums of rows in the oblique view (High and Low; the top view draws the round tower
## piece).
func _ob_drums_on() -> bool:
	return not _drums.is_empty()


## A trace fort's corner tower in the oblique view (Portobelo and the fort's place, docs/design/siege_and_towns.md):
## a round drum of radius r (the sim's round solid on the trace's corner) in DRUM_SIDES faces of the wall's outer
## stone from the ground to the merlons' top, its platform at the walk's height hm (the walk turns the corner over
## it, the fort's guns stand on it), a ring of merlons DRUM_MERLON_T thick round its rim. The round tower piece at
## the sim's radius stood 18 m tall over 6 m walls, its men and guns sunk in it.
func _ob_drum(c: Vector2, r: float, hm: float) -> void:
	var w0 := _ob_wkey.size()
	var zt := hm + MERLON_H + 0.3
	var base := BoardView.near_px(c * k) + r * 0.8 * k * BoardView.OBLIQUE_SIN
	var po := PackedVector2Array()
	var pi := PackedVector2Array()
	for i in DRUM_SIDES + 1:
		var a := TAU * float(i % DRUM_SIDES) / float(DRUM_SIDES)
		var u := Vector2(cos(a), sin(a))
		po.append(c + u * r)
		pi.append(c + u * maxf(r - DRUM_MERLON_T, 0.5))
	for i in DRUM_SIDES:
		_ob_face(po[i], po[i + 1], 0.0, zt, WK_OUT, base)
		_ob_face(pi[i + 1], pi[i], hm, zt, WK_MERLON, base)
		_ob_top(pi[i], pi[i + 1], c, c, hm, WK_WALK, base)
		_ob_top(po[i], po[i + 1], pi[i], pi[i + 1], zt, WK_MTOP, base)
	# (A stretch of its own with no facing, as a stair's: never fades.)
	_ob_seg.append([c, c, Vector2.ZERO, 0.0, w0, _ob_wkey.size() - w0])
	for w in _ob_wkey.size() - w0:
		_ob_wseg.append(_ob_seg.size() - 1)


## The fort ring's salients (the corners that turn toward the inside by 25 degrees or more: a bastion's tip, a corner drum), sharpest
## first: [point on the outer face (m), outward unit vector, turn (rad), the drum's radius or 0, the centre line's vertex, the walk's
## inner point at the vertex].
func _fort_salients() -> Array:
	var res: Array = []
	if _rings.is_empty():
		return res
	var t: float = _rings[0][1]
	var pp := clampf(float(int(lay.get("pp", 2))), 1.0, 4.0)
	var p := _ring_pts(_rings[0][0])
	var nv := p.size()
	if nv < 3:
		return res
	for i in nv:
		var d0 := (p[i] - p[(i + nv - 1) % nv]).normalized()
		var d1 := (p[(i + 1) % nv] - p[i]).normalized()
		var turn := atan2(d0.x * d1.y - d0.y * d1.x, d0.dot(d1))
		if turn < deg_to_rad(25.0):
			continue
		var n0 := Vector2(-d0.y, d0.x)
		var n1 := Vector2(-d1.y, d1.x)
		var den := 1.0 + n0.dot(n1)
		var m := (n0 + n1) / maxf(den, 0.0001)
		var outv := -(n0 + n1).normalized()
		var vo := -t * 0.5
		var pos: Vector2
		if den < 0.05 or m.length() * absf(vo) > MITRE_MAX * t:
			pos = p[i] + (n0 + n1) * 0.5 * vo
		else:
			pos = p[i] + m * vo
		var dr := 0.0
		for tw in _drums:
			if Vector2(float(tw[0]), float(tw[1])).distance_to(p[i]) < 1.5:
				dr = float(tw[2])
				pos = Vector2(float(tw[0]), float(tw[1])) + outv * _drum_radius_at(dr, outv)
		var vi := minf(-t * 0.5 + pp + WALK_W, t * 0.5 - 0.5) - 0.4
		var inner_pt: Vector2 = p[i] + (m if den >= 0.05 else (n0 + n1) * 0.5) * vi
		if dr > 0.0:
			inner_pt = p[i] - outv * (dr - DRUM_MERLON_T - 0.7)
		res.append([pos, outv, turn, dr, p[i], inner_pt])
	res.sort_custom(func(x, y): return float(x[2]) > float(y[2]))
	return res


## The drum polygon's radius in the direction `u` (the faces' flats: DRUM_SIDES, circumradius r).
static func _drum_radius_at(r: float, u: Vector2) -> float:
	var sec := TAU / float(DRUM_SIDES)
	var ph := fposmod(atan2(u.y, u.x), sec) - sec * 0.5
	return r * cos(sec * 0.5) / cos(ph)


## Where a West fort's three models stand (game/fort3d.gd): {"hm" the walk's height, "garitas" [[x, y, nx, ny]] (the sharpest salients,
## at most FORT_GARITA_MAX, none within 6 m of a gate), "gate" [x, y, nx, ny] (the main gate's middle on the wall's outer face),
## "flag" [x, y, nx, ny] (the platform of the salient nearest the main gate, at its inner edge)}; empty without the fort's look.
func fort_marks() -> Dictionary:
	if not _fort_look() or _rings.is_empty():
		return {}
	if not _marks.is_empty():
		return _marks
	var t: float = _rings[0][1]
	var res := {"hm": float(_rings[0][2]), "garitas": [], "gate": [], "flag": []}
	var gates: Array = lay.get("gates", [])
	var main := -1
	for g in gates.size():
		if int((gates[g] as Dictionary).get("main", 0)) != 0:
			main = g
			break
	if main < 0:
		for g in gates.size():
			if main < 0 or int((gates[g] as Dictionary).get("hw", 4)) > int((gates[main] as Dictionary).get("hw", 4)):
				main = g
	var gc := Vector2.ZERO
	if main >= 0 and int((gates[main] as Dictionary).get("hw", 4)) >= 4:
		var gd: Dictionary = gates[main]
		var ang := float(int(gd["dir"])) * TAU / 1024.0
		var gn := Vector2(cos(ang), sin(ang))
		gc = Vector2(float(gd["x"]), float(gd["y"]))
		var go := gc + gn * t * 0.5
		res["gate"] = [go.x, go.y, gn.x, gn.y]
		res["gate_g"] = main   # (the sim's gate index: the model goes once it is broken, game/fort3d.gd)
	var sal := _fort_salients()
	var near_i := -1
	var near_d := 1e9
	for i in sal.size():
		var s_: Array = sal[i]
		var far := true
		for gd2 in gates:
			if (s_[0] as Vector2).distance_to(Vector2(float(gd2["x"]), float(gd2["y"]))) < 6.0:
				far = false
		if far and (res["garitas"] as Array).size() < FORT_GARITA_MAX:
			(res["garitas"] as Array).append([(s_[0] as Vector2).x, (s_[0] as Vector2).y, (s_[1] as Vector2).x, (s_[1] as Vector2).y])
		var dg := (s_[4] as Vector2).distance_to(gc)
		if dg < near_d:
			near_d = dg
			near_i = i
	if near_i >= 0 and main >= 0:
		var sf: Array = sal[near_i]
		var fp: Vector2 = sf[5]
		res["flag"] = [fp.x, fp.y, (sf[1] as Vector2).x, (sf[1] as Vector2).y]
	_marks = res
	return res


## A West fort's corner tower: the drum of the oblique rows in the fort's look: a flared foot (the batter all round), the cordon, a
## parapet round the platform cut by 4 to 6 embrasures on its outer arc (a side of the polygon each, the sill 0.55 m above the platform).
func _ob_drum_fort(c: Vector2, r: float, hm: float) -> void:
	var w0 := _ob_wkey.size()
	var zt := hm + MERLON_H
	var zl := zt - FORT_SPLAY
	var zs := _dm(hm + FORT_SILL)
	var zb := _dm(hm * FORT_BATTER_UP)
	var base := BoardView.near_px(c * k) + r * 0.8 * k * BoardView.OBLIQUE_SIN
	var sec := TAU / float(DRUM_SIDES)
	# The outward direction: the salient at this drum.
	var outv := Vector2.ZERO
	for sl in _fort_salients():
		if (sl[4] as Vector2).distance_to(c) < 1.5:
			outv = sl[1]
	if outv == Vector2.ZERO and not _rings.is_empty():
		var cen := Vector2.ZERO
		var pts := _ring_pts(_rings[0][0])
		for q in pts:
			cen += q
		outv = (c - cen / float(maxi(pts.size(), 1))).normalized()
	var emb := PackedByteArray()
	emb.resize(DRUM_SIDES)
	var ne := clampi(roundi(r * 0.75), 4, 6)
	var a_out := atan2(outv.y, outv.x)
	for q in ne:
		var ang := a_out + (float(q) - float(ne - 1) * 0.5) * sec * 2.0
		emb[posmod(int(floor(ang / sec)), DRUM_SIDES)] = 1
	var pf := PackedVector2Array()
	var po := PackedVector2Array()
	var pc := PackedVector2Array()
	var pi := PackedVector2Array()
	for i in DRUM_SIDES + 1:
		var a := TAU * float(i % DRUM_SIDES) / float(DRUM_SIDES)
		var u := Vector2(cos(a), sin(a))
		pf.append(c + u * (r + FORT_BATTER))
		po.append(c + u * r)
		pc.append(c + u * (r + FORT_CORDON_OUT))
		pi.append(c + u * maxf(r - DRUM_MERLON_T, 0.5))
	for i in DRUM_SIDES:
		_ob_slope(pf[i], pf[i + 1], po[i], po[i + 1], 0.0, zb, 5, base)
		_ob_face(po[i], po[i + 1], zb, zs, WK_OUT, base)
		_ob_slope(po[i], po[i + 1], pc[i], pc[i + 1], hm - 0.2, hm - 0.1, 7, base)
		_ob_face(pc[i], pc[i + 1], hm - 0.1, hm + 0.1, WK_CAP, base)
		_ob_slope(pc[i], pc[i + 1], po[i], po[i + 1], hm + 0.1, hm + 0.2, 7, base)
		_ob_top(pi[i], pi[i + 1], c, c, hm, WK_WALK, base)
		_ob_face(pi[i + 1], pi[i], hm, zs, WK_MERLON, base)
		if emb[i] != 0:
			# (The slot in the middle of the side: 1.6 m at the face, 1.0 m at the parapet's inner edge, as on the straight stretches.)
			var f_o := FORT_EMB_OUT * 0.5 / maxf(po[i].distance_to(po[i + 1]), 0.1)
			var f_i := FORT_EMB_IN * 0.5 / maxf(pi[i].distance_to(pi[i + 1]), 0.1)
			var o1 := po[i].lerp(po[i + 1], 0.5 - f_o)
			var o2 := po[i].lerp(po[i + 1], 0.5 + f_o)
			var i1 := pi[i].lerp(pi[i + 1], 0.5 - f_i)
			var i2 := pi[i].lerp(pi[i + 1], 0.5 + f_i)
			_ob_top(o1, o2, i1, i2, zs, WK_RAMP, base)
			_ob_block([po[i], pi[i], 0.0, false], [o1, i1, 0.0], zs, zt, zl, base, true)
			_ob_block([o2, i2, 0.0, true], [po[i + 1], pi[i + 1], 0.0], zs, zt, zl, base, false)
		else:
			_ob_block([po[i], pi[i], 0.0, false], [po[i + 1], pi[i + 1], 0.0], zs, zt, zl, base, false)
	_ob_seg.append([c, c, Vector2.ZERO, 0.0, w0, _ob_wkey.size() - w0])
	for w in _ob_wkey.size() - w0:
		_ob_wseg.append(_ob_seg.size() - 1)


# ------------------------------------------------- gates and square towers as rows ----

## Whether a turn (1/1024) is off the axes by more than AXIS_TOL.
static func _off_axis(d: int) -> bool:
	var m := d & 255
	# (The 3D view builds every gate and square tower as rows: real geometry, which turns with the table; step two.)
	return ALL_MESH or BoardView.v3d or (m > AXIS_TOL and m < 256 - AXIS_TOL)


## Whether instance i is drawn as rows in the oblique view: a gate or a square tower whose stretch is not axis-aligned.
func _ob_is_mesh(i: int) -> bool:
	if _rings.is_empty():
		return false
	if i_gate[i] >= 0:
		return _off_axis(int(lay["gates"][i_gate[i]]["dir"]))
	if _sq_inst.has(i):
		return _off_axis(int(roundf(float((_sq_inst[i] as Array)[3]) * 1024.0 / TAU)))
	return false


## A prism in a local frame (origin c, `e` along the wall, `n` outward): u in [u0, u1], v in [v0, v1], from z0 to z1,
## its four faces (bit 0 the outer face (+n), 1 the +e face, 2 the inner face, 3 the -e face) of `kind` and a top of
## `top` (-1: none), every row carrying `cw` (a gate's flag). The faces run so that each one's right is outward.
func _ob_prism(c: Vector2, e: Vector2, n: Vector2, u0: float, u1: float, v0: float, v1: float, z0: float, z1: float,
		base: float, kind: int, top: int, cw: float, sides := 15) -> void:
	if u1 - u0 < 0.01 or v1 - v0 < 0.01 or z1 - z0 < 0.01:
		return
	var p0 := c + e * u0 + n * v1
	var p1 := c + e * u1 + n * v1
	var p2 := c + e * u1 + n * v0
	var p3 := c + e * u0 + n * v0
	if sides & 1 != 0:
		_ob_face(p0, p1, z0, z1, kind, base, -1.0, 0.0, cw)
	if sides & 2 != 0:
		_ob_face(p1, p2, z0, z1, kind, base, -1.0, 0.0, cw)
	if sides & 4 != 0:
		_ob_face(p2, p3, z0, z1, kind, base, -1.0, 0.0, cw)
	if sides & 8 != 0:
		_ob_face(p3, p0, z0, z1, kind, base, -1.0, 0.0, cw)
	if top >= 0:
		_ob_top(p0, p1, p3, p2, z1, top, base, -1.0, cw)


## Every gate's piece as rows in the oblique view, in the gate's own frame (the gate's outward normal, the sim's
## "dir", is the wall's), so a gate in an angled stretch stands along it: jamb piers either side of the opening
## (stone; the timber ring's two posts a side), the outer lintel with its merlons, the inner deck, the door leaves
## (shut: across the opening; open: swung in along the passage sides; broken: the jambs' stumps, stones and a beam
## down) and the passage floor. Parts are appended back to front as the camera sees them. `t` the wall's thickness,
## `hm` its height.
func _ob_gate_rows(t: float, hm: float) -> void:
	var gates: Array = lay.get("gates", [])
	_gate_rows.resize(gates.size())
	for g in gates.size():
		var gd: Dictionary = gates[g]
		_gate_rows[g] = []
		if not _off_axis(int(gd["dir"])):
			continue
		var ang := float(int(gd["dir"])) * TAU / 1024.0
		var n := Vector2(cos(ang), sin(ang))
		var e := Vector2(-n.y, n.x)
		var c := Vector2(float(gd["x"]), float(gd["y"]))
		var hw := float(int(gd.get("hw", 4)))
		var st: int = _gate_state[g] if g < _gate_state.size() else BattleSim.GATE_CLOSED
		var flash := 1.0 if (g < _gate_hit.size() and _gate_hit[g] != 0) else 0.0
		var sw := GATE_ROW + flash
		var dw := DOOR_ROW + flash
		var base := BoardView.near_px(c * k) + t * 0.5 * k * BoardView.OBLIQUE_SIN
		var w0 := _ob_wkey.size()
		var dd := t if _fort else t + 1.0   # the piece's depth: the wall's thickness and a half metre either side (a West fort's: the thickness, the frontispiece stands on its face)
		var vh := dd * 0.5
		var jh := hm   # (the jambs, the lintel and the deck flush with the walk the men stand on: they were max(hm + 1, 7 hw / 4), up to 4 m over the men beside a gate)
		var zd := clampf(4.6 * hw / 4.0, 2.4, jh - 1.4)   # the door's height
		# The parts, each [depth along the camera's view (n . y x v), builder id]: far parts first.
		var parts: Array = [[n.y * vh, 0], [n.y * (vh - GATE_DOOR_V), 1], [n.y * (-vh + GATE_DECK * 0.5), 2], [-1000.0, 3]]
		parts.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		for pt in parts:
			match int(pt[1]):
				0:   # the outer lintel over the opening (the jambs are part 3's); a broken gate has none
					if st != BattleSim.GATE_BROKEN:
						_ob_gate_lintel(c, e, n, hw, vh, jh, zd, base, sw)
				1:   # the door
					_ob_gate_door(c, e, n, hw, vh, zd, base, dw, st, g)
				2:   # the inner deck
					if st != BattleSim.GATE_BROKEN:
						_ob_gate_deck(c, e, n, hw, vh, jh, zd, base, sw)
				3:   # the passage floor, then the jambs
					# (stone gates only: a flat WK_RAMP top reads as a vertical face in the timber shader, its height the quad's pixel y,
					# an 8 m slab rising off the screen; the timber gate's passage is the ground)
					if not _timber:
						_ob_prism(c, e, n, -hw, hw, -vh, vh, 0.0, 0.03, base, WK_CAP, WK_RAMP, dw, 0)
					_ob_gate_jambs(c, e, n, hw, vh, jh, base, sw, st, g)
		var nr := _ob_wkey.size() - w0
		_ob_seg.append([c, c, Vector2.ZERO, 0.0, w0, nr])
		for w in nr:
			_ob_wseg.append(_ob_seg.size() - 1)
		_gate_rows[g] = [w0, nr]


## The jamb piers: stone blocks (the broken gate's stumps, three heights down the passage), the timber ring's posts.
func _ob_gate_jambs(c: Vector2, e: Vector2, n: Vector2, hw: float, vh: float, jh: float, base: float, sw: float,
		st: int, g: int) -> void:
	for sd in [-1.0, 1.0]:
		var u0: float = hw if sd > 0.0 else -hw - GATE_JAMB
		var u1: float = hw + GATE_JAMB if sd > 0.0 else -hw
		if st == BattleSim.GATE_BROKEN:
			var vs := vh * 2.0 / 3.0
			for q in 3:
				var hq := (0.9 + 2.6 * _hf(g * 7 + q, int(sd) + 5)) * hw / 4.0
				var va := -vh + vs * q
				if _timber:
					_ob_prism(c, e, n, u0 + 0.2, u1 - 0.2, va + 0.2, va + vs - 0.2, 0.0, hq, base, WK_OUT, -1, sw)
				else:
					_ob_prism(c, e, n, u0, u1, va, va + vs, 0.0, hq, base, WK_CAP, WK_WALK, sw)
			continue
		if _timber:
			for vq in [-vh + 0.7, vh - 0.7]:
				_ob_prism(c, e, n, u0 + 0.2, u1 - 0.2, vq - 0.5, vq + 0.5, 0.0, jh, base, WK_OUT, -1, sw)
		else:
			_ob_prism(c, e, n, u0, u1, -vh, vh, 0.0, jh, base, WK_CAP, WK_WALK, sw)


## The outer lintel: over the opening from the door's height to the jambs' top, the merlons along its outer edge (the
## timber ring: a beam).
func _ob_gate_lintel(c: Vector2, e: Vector2, n: Vector2, hw: float, vh: float, jh: float, zd: float, base: float,
		sw: float) -> void:
	if _timber:
		_ob_prism(c, e, n, -hw - 0.2, hw + 0.2, vh - 1.0, vh - 0.4, jh - 0.9, jh - 0.35, base, WK_CAP, WK_WALK, sw)
		return
	var zt := jh + MERLON_H
	var v1 := vh - 0.9
	var v2 := vh - GATE_JAMB
	if _fort:
		var fa := c + e * -hw + n * vh
		var fb := c + e * hw + n * vh
		var fq := c + e * -hw + n * (vh - 2.0)
		var fr := c + e * hw + n * (vh - 2.0)
		_ob_face(c + e * hw + n * v2, c + e * -hw + n * v2, zd, jh, WK_CAP, base, -1.0, 0.0, sw)
		_ob_face(fa, fb, zd, zt - FORT_SPLAY * 0.5, WK_OUT, base, -1.0, 0.0, sw)
		_ob_face(fr, fq, jh, zt, WK_MERLON, base, -1.0, 0.0, sw)
		_ob_top(fa, fb, fq, fr, jh, WK_WALK, base, -1.0, sw)
		_ob_top(fa, fb, fq, fr, zt - FORT_SPLAY * 0.5, WK_MTOP, base, -1.0, sw)   # (flat: a gate's rows take no sloped row, the flash rewrites custom.w)
		return
	var pa := c + e * -hw + n * vh
	var pb := c + e * hw + n * vh
	var qa := c + e * -hw + n * v1
	var qb := c + e * hw + n * v1
	var ra := c + e * -hw + n * v2
	var rb := c + e * hw + n * v2
	_ob_face(rb, ra, zd, jh, WK_CAP, base, -1.0, 0.0, sw)             # (its inner face)
	_ob_face(pa, pb, zd, zt, WK_OUT, base, -1.0, 0.0, sw)                   # (its outer face, the merlon band on top)
	_ob_face(qb, qa, jh, zt, WK_MERLON, base, -1.0, 0.0, sw)
	_ob_top(pa, pb, ra, rb, jh, WK_WALK, base, -1.0, sw)
	_ob_top(pa, pb, qa, qb, zt, WK_MTOP, base, -1.0, sw)


## The inner deck over the passage's inner end (a timber ring: planks on a beam).
func _ob_gate_deck(c: Vector2, e: Vector2, n: Vector2, hw: float, vh: float, jh: float, zd: float, base: float,
		sw: float) -> void:
	if _timber:
		_ob_prism(c, e, n, -hw - 0.2, hw + 0.2, -vh, -vh + GATE_DECK, jh - 0.7, jh - 0.4, base, WK_CAP, WK_WALK, sw)
	else:
		_ob_prism(c, e, n, -hw, hw, -vh, -vh + GATE_DECK, zd, jh - 0.2, base, WK_CAP, WK_WALK, sw)


## The door leaves by the gate's state: shut, two leaves across the opening a little in from the outer face; open,
## swung back along the passage's sides; broken, a few stones and a fallen beam on the floor.
func _ob_gate_door(c: Vector2, e: Vector2, n: Vector2, hw: float, vh: float, zd: float, base: float, dw: float,
		st: int, g: int) -> void:
	if st == BattleSim.GATE_CLOSED:
		var vd := vh - GATE_DOOR_V
		for sd in [-1.0, 1.0]:
			var u0: float = 0.04 if sd > 0.0 else -hw
			var u1: float = hw if sd > 0.0 else -0.04
			_ob_prism(c, e, n, u0, u1, vd - 0.25, vd + 0.25, 0.0, zd, base, WK_CAP, WK_WALK, dw)
	elif st == BattleSim.GATE_OPEN:
		var zl := zd * 0.75
		for sd in [-1.0, 1.0]:
			var uc: float = (hw - 0.3) * sd
			_ob_prism(c, e, n, uc - 0.18, uc + 0.18, -vh + GATE_DECK, vh - 1.8, 0.0, zl, base, WK_CAP, WK_WALK, dw)
	else:
		for q in 9:
			var uu := (_hf(g * 5 + q, 11) * 2.0 - 1.0) * (hw - 0.8)
			var vv := (_hf(g * 3 + q, 17) * 2.0 - 1.0) * (vh - 0.9)
			var sz := 0.4 + 0.7 * _hf(g + q * 13, 23)
			var hq := 0.15 + 0.35 * _hf(g * 11 + q, 29)
			_ob_prism(c, e, n, uu - sz * 0.5, uu + sz * 0.5, vv - sz * 0.35, vv + sz * 0.35, 0.0, hq, base, WK_CAP, WK_WALK, GATE_ROW)
		# (the fallen beam: along the passage, a little off its middle)
		_ob_prism(c, e, n, -0.9, -0.5, -vh + 2.0, vh - 2.5, 0.0, 0.4, base, WK_CAP, WK_WALK, dw)


## A stone square tower (the plans' tower_sq: tools/battlekit b_tower_sq, a body 0.87 r a side) as rows along its own
## angle (the sim's tower list gives it, on the stretch's direction): four faces to the platform at 9.9 / 6.1 r with
## the merlon band on top, the merlons' inner faces and tops, the platform. A stretch of its own, never fading.
func _ob_sqtower(c: Vector2, r: float, ang: float, hm: float) -> void:
	var sc := r / 6.1
	var hb := 5.3 * sc
	var zp := hm if hm > 0.0 else 9.9 * sc   # (the platform at the walk's height, where the sim stands its men; was 9.9 / 6.1 r, 1-3 m over them)
	var zt := zp + 1.3 * sc
	var n := Vector2(cos(ang), sin(ang))
	var e := Vector2(-n.y, n.x)
	var w0 := _ob_wkey.size()
	var base := BoardView.near_px(c * k) + r * 0.8 * k * BoardView.OBLIQUE_SIN
	var po: Array = []
	var pi: Array = []
	for q in 4:
		var a := (e * (hb if q == 1 or q == 2 else -hb)) + (n * (hb if q < 2 else -hb))
		po.append(c + a)
		pi.append(c + a * (1.0 - 1.0 / hb))
	po.append(po[0])
	pi.append(pi[0])
	for q in 4:
		_ob_face(po[q], po[q + 1], 0.0, zt, WK_OUT, base)
		_ob_face(pi[q + 1], pi[q], zp, zt, WK_MERLON, base)
		_ob_top(pi[q], pi[q + 1], c, c, zp, WK_WALK, base)
		_ob_top(po[q], po[q + 1], pi[q], pi[q + 1], zt, WK_MTOP, base)
	_ob_seg.append([c, c, Vector2.ZERO, 0.0, w0, _ob_wkey.size() - w0])
	for w in _ob_wkey.size() - w0:
		_ob_wseg.append(_ob_seg.size() - 1)


## A wall ring's vertices (metres): close points merged, counter-clockwise (area > 0: the inside on the left), as
## _wall_ring takes them.
static func _ring_pts(poly: PackedInt32Array) -> PackedVector2Array:
	var p := PackedVector2Array()
	for e in poly.size() / 2:
		var q := Vector2(poly[e * 2], poly[e * 2 + 1])
		if p.is_empty() or p[p.size() - 1].distance_to(q) >= 0.5:
			p.append(q)
	while p.size() > 1 and p[0].distance_to(p[p.size() - 1]) < 0.5:
		p.remove_at(p.size() - 1)
	var area := 0.0
	for e in p.size():
		var e2 := (e + 1) % p.size()
		area += p[e].x * p[e2].y - p[e2].x * p[e].y
	if area <= 0.0:
		p.reverse()
	return p


## One stretch's rows: `a` and `b` the four lines' points at its start and end (metres; outer, merlons' inner edge,
## walk's inner edge, inner), caps where the wall is cut at its start (cs) or end (ce). Its sort keys: the stretch's
## nearness, the faces turned away first, then the tops lowest first, then the faces toward the camera.
## `inner` false: a stone stair's notch (no inner rampart, its step or face: the flight stands there); ics / ice: the
## rampart ends at the start / end of this piece against a notch (its cut face).
func _ob_wseg_rows(a: Array, b: Array, t: float, hm: float, cs: bool, ce: bool, inner := true, ics := false,
		ice := false) -> void:
	var w0 := _ob_wkey.size()
	var ca: Vector2 = (a[0] + a[3]) * 0.5
	var cb: Vector2 = (b[0] + b[3]) * 0.5
	var base := BoardView.near_px((ca + cb) * 0.5 * k)
	if _timber:
		_ob_tseg_rows(a, b, hm, cs, ce, base)
		var outw0: Vector2 = (b[0] - a[0]).normalized()
		_ob_seg.append([ca, cb, Vector2(outw0.y, -outw0.x), t, w0, _ob_wkey.size() - w0])
		for w in _ob_wkey.size() - w0:
			_ob_wseg.append(_ob_seg.size() - 1)
		return
	if _fort:
		_ob_fort_rows(a, b, hm, cs, ce, inner, ics, ice, base)
		var fo: Vector2 = (b[0] - a[0]).normalized()
		_ob_seg.append([ca, cb, Vector2(fo.y, -fo.x), t, w0, _ob_wkey.size() - w0])
		for w in _ob_wkey.size() - w0:
			_ob_wseg.append(_ob_seg.size() - 1)
		return
	var zt := hm + (STAKE_TIP if _timber else MERLON_H)
	var zr := maxf(hm - RAMP_DROP, 0.5)
	_ob_face(a[0], b[0], 0.0, zt, WK_OUT, base)
	_ob_face(b[1], a[1], hm, zt, WK_MERLON, base)
	if inner:
		_ob_face(b[2], a[2], zr, hm, WK_STEP, base)
		_ob_face(b[3], a[3], 0.0, zr, WK_IN, base)
	if cs:   # (facing back along the wall: A to B outward)
		_ob_face(a[2], a[0], 0.0, hm, WK_CAP, base)
		if inner:
			_ob_face(a[3], a[2], 0.0, zr, WK_CAP, base)
		_ob_face(a[1], a[0], hm, zt, WK_CAP, base)
	if ce:
		_ob_face(b[0], b[2], 0.0, hm, WK_CAP, base)
		if inner:
			_ob_face(b[2], b[3], 0.0, zr, WK_CAP, base)
		_ob_face(b[0], b[1], hm, zt, WK_CAP, base)
	if ics:
		_ob_face(a[3], a[2], 0.0, zr, WK_CAP, base)
	if ice:
		_ob_face(b[2], b[3], 0.0, zr, WK_CAP, base)
	if inner:
		_ob_top(a[2], b[2], a[3], b[3], zr, WK_RAMP, base)
	_ob_top(a[0], b[0], a[2], b[2], hm, WK_WALK, base)
	if not _timber:
		_ob_top(a[0], b[0], a[1], b[1], zt, WK_MTOP, base)
	var outw: Vector2 = (b[0] - a[0]).normalized()
	outw = Vector2(outw.y, -outw.x)
	var si := _ob_seg.size()
	_ob_seg.append([ca, cb, outw, t, w0, _ob_wkey.size() - w0])
	for w in _ob_wkey.size() - w0:
		_ob_wseg.append(si)


# ---------------------------------------------------------------- the West's forts (3D view) ----

## Whether the walls take the West fort's look: the 3D view, a stone ring of a West town's fort (`lay.west`: the trace fort's walls are
## the only West ring), and not switched off (`--no-fort-look`, `?fortlook=0`: the medieval rows as before).
func _fort_look() -> bool:
	return BoardView.v3d and not _timber and int(lay.get("west", 0)) != 0 and Fort3D.look_on()


## A height in whole decimetres (a row's foot is carried as dm in its code).
static func _dm(z: float) -> float:
	return roundf(z * 10.0) / 10.0


## A sloped top: the quad between the line A0 -> B0 (its height z0) and A1 -> B1 (its height z1), the batter's wedge, the cordon's
## chamfers, the parapet's splayed top. `kind` picks the shading in the shader (5 the render face, 6 the coping, 7 the dressed stone).
func _ob_slope(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2, z0: float, z1: float, kind: int, base: float) -> void:
	if a0.distance_squared_to(b0) + a1.distance_squared_to(b1) < 0.0004:
		return
	var code := float(WALL_ROW + kind + 8 * clampi(roundi(z0 * 10.0), 0, 200))
	_ob_wall.append_array(PackedFloat32Array([a0.x * k, b0.x * k, 0.0, a1.x * k, a0.y * k, b0.y * k, 0.0, a1.y * k,
		code, (b1.x - b0.x) * k, (b1.y - b0.y) * k, FORT_SLOPE + (z0 - z1 + 6.0) * 2.0]))
	_ob_wkey.append(base + 0.004 + z0 * 0.0005)


## A face cut to a triangle: its base on the ground edge A -> B at z0, its top rising from z0 at A to z1 at B (the batter's end, a
## cheek's upper half).
func _ob_tri(pa: Vector2, pb: Vector2, z0: float, z1: float, kind: int, base: float) -> void:
	_ob_face(pa, pb, z0, z1, kind, base, -1.0, 0.0, FORT_CAP)


## The embrasures of the edge being built (p = centre of the outer line's start O0 ... see _emb): positions along the outer line, spaced
## about FORT_EMB_GAP over each clear bay of every standing stretch: FORT_EDGE_CLEAR from a corner, a gate, a tower, a breach and a stair
## (the embrasure's half width kept clear as well).
func _fort_embrasures(o0: Vector2, o1: Vector2, d: Vector2, n: Vector2, l: float, stand: Array, notch: Array) -> void:
	var lo := (o1 - o0).dot(d)
	if lo < 1.0 or l < 1.0:
		return
	var sc := lo / l
	var m := FORT_EDGE_CLEAR + FORT_EMB_OUT * 0.5
	for iv in stand:
		var z0 := float(iv[0]) * sc + m
		var z1 := float(iv[1]) * sc - m
		var zones: Array = [[z0, z1]]
		for nt in notch:
			var cut: Array = []
			var n0 := float(nt[0]) * sc - m
			var n1 := float(nt[1]) * sc + m
			for zz in zones:
				if n1 <= float(zz[0]) or n0 >= float(zz[1]):
					cut.append(zz)
					continue
				if n0 > float(zz[0]):
					cut.append([zz[0], n0])
				if n1 < float(zz[1]):
					cut.append([n1, zz[1]])
			zones = cut
		for zz in zones:
			var len_z := float(zz[1]) - float(zz[0])
			if len_z < 0.0:
				continue
			var cnt := maxi(roundi(len_z / FORT_EMB_GAP), 1)
			for q in cnt:
				_emb.append([float(zz[0]) + len_z * (float(q) + 0.5) / float(cnt), o0, d, n])


## A West fort's wall stretch (a, b: the lines at its two ends as _ob_wseg_rows': 0 the outer face, 1 the parapet's inner edge, 2 the
## walk's inner edge, 3 the inner face, 4 the batter's foot, 5 the cordon's front): the batter (a sloped wedge from the ground out to
## FORT_BATTER up to 55 % of the walk, a cap triangle at each cut end), the outer face above it, the cordon (a half round of two
## chamfers and a front, in pale stone) at the walk's height, the parapet as blocks with an embrasure between them (the cheeks slanted
## from 1.0 m at the inner side to 1.6 m at the face, the sill 0.55 m above the walk, the top splayed), the walk and the inner faces as
## before.
func _ob_fort_rows(a: Array, b: Array, hm: float, cs: bool, ce: bool, inner: bool, ics: bool, ice: bool, base: float) -> void:
	var zt := hm + MERLON_H
	var zr := maxf(hm - RAMP_DROP, 0.5)
	var zb := _dm(hm * FORT_BATTER_UP)
	var zs := _dm(hm + FORT_SILL)
	var zl := zt - FORT_SPLAY
	# The batter, the face over it up to the sill, the cordon.
	_ob_slope(a[4], b[4], a[0], b[0], 0.0, zb, 5, base)
	_ob_face(a[0], b[0], zb, zs, WK_OUT, base)
	_ob_slope(a[0], b[0], a[5], b[5], hm - 0.2, hm - 0.1, 7, base)
	_ob_face(a[5], b[5], hm - 0.1, hm + 0.1, WK_CAP, base)
	_ob_slope(a[5], b[5], a[0], b[0], hm + 0.1, hm + 0.2, 7, base)
	# The inner face of the parapet up to the sill, the inner steps, the walk.
	_ob_face(b[1], a[1], hm, zs, WK_MERLON, base)
	if inner:
		_ob_face(b[2], a[2], zr, hm, WK_STEP, base)
		_ob_face(b[3], a[3], 0.0, zr, WK_IN, base)
	if cs:   # (facing back along the wall: A to B outward)
		_ob_tri(a[4], a[0], 0.0, zb, WK_CAP, base)
		_ob_face(a[2], a[0], 0.0, hm, WK_CAP, base)
		if inner:
			_ob_face(a[3], a[2], 0.0, zr, WK_CAP, base)
		_ob_face(a[1], a[0], hm, zs, WK_CAP, base)
		_ob_face(a[1], a[0], zs, zt, WK_CAP, base)
	if ce:
		_ob_tri(b[4], b[0], 0.0, zb, WK_CAP, base)
		_ob_face(b[0], b[2], 0.0, hm, WK_CAP, base)
		if inner:
			_ob_face(b[2], b[3], 0.0, zr, WK_CAP, base)
		_ob_face(b[0], b[1], hm, zs, WK_CAP, base)
		_ob_face(b[0], b[1], zs, zt, WK_CAP, base)
	if ics:
		_ob_face(a[3], a[2], 0.0, zr, WK_CAP, base)
	if ice:
		_ob_face(b[2], b[3], 0.0, zr, WK_CAP, base)
	if inner:
		_ob_top(a[2], b[2], a[3], b[3], zr, WK_RAMP, base)
	_ob_top(a[0], b[0], a[2], b[2], hm, WK_WALK, base)
	# The parapet: blocks between the embrasures that fall in this stretch (an embrasure on a seam is cut by both).
	var ob: Vector2 = a[0]
	var oe: Vector2 = b[0]
	var o0: Vector2 = Vector2.ZERO
	var d := (oe - ob).normalized()
	var n := Vector2(-d.y, d.x)
	var pp := ((a[1] as Vector2) - (a[0] as Vector2)).dot(n)
	var ua := 0.0
	var ub := (oe - ob).dot(d)
	if _emb.size() > 0:
		o0 = _emb[0][1]
		ua = (ob - o0).dot(d)
		ub = (oe - o0).dot(d)
	# (A block's end: [outer point, inner point, u of the outer point, whether it is an embrasure's far cheek].)
	var cur: Array = [ob, a[1], ua, false]
	var hw_o := FORT_EMB_OUT * 0.5
	var hw_i := FORT_EMB_IN * 0.5
	for em in _emb:
		var uc: float = em[0]
		if uc + hw_o <= ua or uc - hw_o >= ub:
			continue
		var op1: Vector2 = o0 + d * (uc - hw_o)
		var op2: Vector2 = o0 + d * (uc + hw_o)
		var ip1: Vector2 = op1 + n * pp + d * (hw_o - hw_i)
		var ip2: Vector2 = op2 + n * pp - d * (hw_o - hw_i)
		if uc - hw_o > float(cur[2]) + 0.02:
			_ob_block(cur, [op1, ip1, uc - hw_o], zs, zt, zl, base, true)
		# the sill, in pale stone (cheeks go with the blocks that end there)
		if uc >= ua and uc < ub:
			_ob_top(op1, op2, ip1, ip2, zs, WK_RAMP, base)
		cur = [op2, ip2, uc + hw_o, true]
	if ub > float(cur[2]) + 0.02:
		_ob_block(cur, [oe, b[1], ub], zs, zt, zl, base, false)


## One parapet block from its start [outer, inner, u] to its end: the outer face, the inner face, the splayed top; the cheek where an
## end meets an embrasure (the block's far end when `cheek_end`, its near end when the start is not the stretch's own).
func _ob_block(s0: Array, s1: Array, zs: float, zt: float, zl: float, base: float, cheek_end: bool) -> void:
	var os: Vector2 = s0[0]
	var is_: Vector2 = s0[1]
	var oe: Vector2 = s1[0]
	var ie: Vector2 = s1[1]
	_ob_face(os, oe, zs, zl, WK_OUT, base)
	_ob_face(ie, is_, zs, zt, WK_MERLON, base)
	_ob_slope(os, oe, is_, ie, zl, zt, 6, base)
	if cheek_end:
		_ob_face(oe, ie, zs, zl, WK_CAP, base)
		_ob_tri(oe, ie, zl, zt, WK_CAP, base)
	if bool(s0[3]):
		_ob_face(os, is_, zs, zl, WK_CAP, base)
		_ob_tri(os, is_, zl, zt, WK_CAP, base)


## A stockade stretch's rows (the timber flag; `a`, `b` as _ob_wseg_rows'): the stakes' outer face from the ground to
## hm + STAKE_TIP, their inner face (line 1), a post row under the middle of the platform and one under its inner edge
## (line 2), the plank platform between lines 1 and 2 at hm, its rail above line 2; nothing over the inner band.
## Explicit sort ranks (the faces' facing rule would put the stakes' inner face over the platform): back to front as
## the camera (south) sees them, for a wall whose inner side faces it and for one whose outer side does.
func _ob_tseg_rows(a: Array, b: Array, hm: float, cs: bool, ce: bool, base: float) -> void:
	var zt := hm + STAKE_TIP
	var inw: Vector2 = (a[3] - a[0]).normalized()
	var in_cam := inw.y > 0.0
	var ma: Vector2 = (a[1] as Vector2).lerp(a[2], 0.5)
	var mb: Vector2 = (b[1] as Vector2).lerp(b[2], 0.5)
	# Ranks: [outer face, inner face, middle posts, platform, inner posts, rail, caps].
	var rk: Array = [0.0, 0.002, 0.004, 0.006, 0.008, 0.010, 0.012] if in_cam \
		else [0.016, 0.012, 0.004, 0.006, 0.002, 0.0, 0.014]
	_ob_face(a[0], b[0], 0.0, zt, WK_OUT, base, rk[0])
	_ob_face(b[1], a[1], 0.0, zt, WK_MERLON, base, rk[1])
	_ob_face(mb, ma, 0.0, hm, WK_STEP, base, rk[2])
	_ob_top(a[1], b[1], a[2], b[2], hm, WK_WALK, base, rk[3])
	_ob_face(b[2], a[2], 0.0, hm, WK_STEP, base, rk[4])
	_ob_face(b[2], a[2], hm, hm + RAIL_H, WK_IN, base, rk[5])
	if cs:
		_ob_face(a[1], a[0], 0.0, zt, WK_CAP, base, rk[6])
		_ob_face(a[2], a[1], hm - 0.3, hm, WK_CAP, base, rk[6])
	if ce:
		_ob_face(b[0], b[1], 0.0, zt, WK_CAP, base, rk[6])
		_ob_face(b[1], b[2], hm - 0.3, hm, WK_CAP, base, rk[6])


## The stairs at the sim's stair points (lay "segs", CityDraw.stair_flights), each a stretch of its own with no facing
## (never fading), keyed just after its wall when the wall's inner side faces the camera and just before it when its
## outer side does (the stockade's rule). A stockade's are plank stairs (the timber flag) running along the wall from
## the ground (toward the stretch's middle, or the way that climbs away from the camera) up to the platform's edge,
## STAIR_W wide; a stone wall's a masonry flight on the sim's own run (_ob_stone_flight).
func _ob_stairs(hm: float) -> void:
	var segs: Array = lay.get("segs", [])
	var fl := CityDraw.stair_flights(lay)
	var rub: PackedByteArray = sim.obs if sim != null and sim.rub_n > 0 else PackedByteArray()
	for i in fl.size():
		var f: Array = fl[i]
		var s: Vector2 = f[0]
		var inw: Vector2 = f[1]
		var w0 := _ob_wkey.size()
		var key := BoardView.near_px(s * k) + (0.03 if inw.y > 0.0 else -0.03)
		var foot: Vector2
		var top: Vector2
		if _timber:
			var a: Array = segs[i / 2]
			if not f[5]:
				continue
			var d := Vector2(int(a[2]) - int(a[0]), int(a[3]) - int(a[1]))
			if d.length() < 1.0:
				continue
			d = d.normalized()
			var up := -d if i % 2 == 0 else d   # (the top toward the stretch's end ...
			if up.y > 0.05:
				up = -up   # (... unless that climbs toward the camera: a stair rising away from it shows its treads)
			foot = s - up * STAIR_RUN
			top = s + up * STAIR_RUN
			var hw := inw * STAIR_W * 0.5
			_ob_top(foot - hw, top - hw, foot + hw, top + hw, hm, WK_MTOP, key, 0.0)
		else:
			if not rub.is_empty():
				var cx := int(s.x / 2.0)
				var cy := int(s.y / 2.0)
				if cx >= 0 and cy >= 0 and cx < sim.ob_w and cy * sim.ob_w + cx < rub.size() \
						and rub[cy * sim.ob_w + cx] == MapGen.C_RUBBLE:
					continue   # (the stretch is breached here: no flight)
			if not f[5]:
				continue   # (two stairs' runs crossing in a corner: CityDraw.stair_flights)
			foot = s + inw * float(f[2])
			top = s + inw * float(f[4])
			_ob_stone_flight(f, hm, key)
		_ob_seg.append([foot, top, Vector2.ZERO, 0.0, w0, _ob_wkey.size() - w0])
		for w in _ob_wkey.size() - w0:
			_ob_wseg.append(_ob_seg.size() - 1)


## A stone wall's stair (docs/design/art_pipeline.md "Stone stairs"; f a CityDraw.stair_flights entry): a masonry flight
## FLIGHT_HW x 2 wide in the inner rampart's notch (_ob_walls), rising from the street at c_foot (the sim's foot D) to
## the walk's height at c_land, then a landing to the walk's inner edge, so the men climbing D -> S -> E are on its
## treads (game/soldier_layer.gd lifts them by the same run). Rows: its sloped top (a WK_WALK top flagged STAIR_ROW in
## custom.w: treads, battlekit.gdshader ob_stair_col), the landing (a walk top), the two sides (WK_CAP faces flagged
## STAIR_ROW, custom.y +1 rising toward B, -1 toward A: their tops stepped) and the landing's sides; the usual ranks
## (faces turned away first, the tops, the faces toward the camera).
func _ob_stone_flight(f: Array, hm: float, key: float) -> void:
	var s: Vector2 = f[0]
	var inw: Vector2 = f[1]
	var al := Vector2(-inw.y, inw.x)
	var hw := al * CityDraw.FLIGHT_HW
	var foot := s + inw * float(f[2])
	var land := s + inw * float(f[3])
	var top := s + inw * float(f[4])
	_ob_top(foot - hw, land - hw, foot + hw, land + hw, hm, WK_WALK, key, -1.0, STAIR_ROW)
	_ob_top(land - hw, top - hw, land + hw, top + hw, hm, WK_WALK, key)
	# (A face's normal is its edge A -> B turned right: toward +al for foot -> land on the +al side.)
	_ob_face(foot + hw, land + hw, 0.0, hm, WK_CAP, key, -1.0, 1.0, STAIR_ROW)
	_ob_face(land - hw, foot - hw, 0.0, hm, WK_CAP, key, -1.0, -1.0, STAIR_ROW)
	_ob_face(land + hw, top + hw, 0.0, hm, WK_CAP, key)
	_ob_face(top - hw, land - hw, 0.0, hm, WK_CAP, key)


## Fences round the garden plots outside the native lesson's village (lay "fields" of kind 2; view only: the sim
## knows no fence): a face per side, posts and two rails, a gap of 3 m in the side facing the village for the gate.
func _ob_fences() -> void:
	for f in fence_runs():
		var pa: Vector2 = f[0]
		var pb: Vector2 = f[1]
		var w0 := _ob_wkey.size()
		var mid := (pa + pb) * 0.5
		_ob_face(pa, pb, 0.0, FENCE_H, WK_RAMP, BoardView.near_px(mid * k), 0.0)
		_ob_seg.append([pa, pb, Vector2.ZERO, 0.0, w0, 1])
		_ob_wseg.append(_ob_seg.size() - 1)


## The garden fences' runs (metres, [a, b] each): each kind-2 field's four sides, the side nearest the village with a
## 3 m gap in its middle. Both views draw them (the top view in _FenceDraw).
func fence_runs() -> Array:
	var out: Array = []
	if int(lay.get("wring", 0)) == 0:
		return out
	var c := Vector2(float(int(lay.get("cx", 0))), float(int(lay.get("cy", 0))))
	for fd in lay.get("fields", []):
		var f: Array = fd
		if int(f[4]) != 2:
			continue
		var r := Rect2(float(int(f[0])), float(int(f[1])), float(int(f[2]) - int(f[0])), float(int(f[3]) - int(f[1]))).grow(-0.5)
		var cs := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		var best := -1
		var bd := 1e9
		for e in 4:
			var m: Vector2 = (cs[e] + cs[(e + 1) % 4]) * 0.5
			if m.distance_to(c) < bd:
				bd = m.distance_to(c)
				best = e
		for e in 4:
			var pa: Vector2 = cs[e]
			var pb: Vector2 = cs[(e + 1) % 4]
			if e == best:
				var m2 := (pa + pb) * 0.5
				var dd := (pb - pa).normalized()
				out.append([pa, m2 - dd * 1.5])
				out.append([m2 + dd * 1.5, pb])
			else:
				out.append([pa, pb])
	return out


## A face row: the vertical quad on the ground edge A -> B (metres) from z0 to z1 metres up, its normal A -> B turned
## to the right (outward for the outer face). Faces turned toward the camera (south) draw over the stretch's tops.
func _ob_face(pa: Vector2, pb: Vector2, z0: float, z1: float, kind: int, base: float, rk := -1.0, cy := 0.0,
		cw := 0.0) -> void:
	if pa.distance_squared_to(pb) < 0.0004 or z1 <= z0:
		return
	var dd := (pb - pa).normalized()
	var rank := 0.02 if -dd.x > 0.0 else 0.0   # (the normal (dd.y, -dd.x) has a southward part)
	if rk >= 0.0:
		rank = rk   # (the stockade's explicit order)
	var code := float(WALL_ROW + kind + 8 * clampi(roundi(z0 * 10.0), 0, 200))
	_ob_wall.append_array(PackedFloat32Array([pa.x * k, pb.x * k, 0.0, 0.0, pa.y * k, pb.y * k, 0.0, z1,
		code, cy, 0.0, cw]))
	_ob_wkey.append(base + rank)


## A top row: the quad between the lines A0 -> B0 and A1 -> B1 (metres) z metres up (B1 as its offset from B0: the
## custom data is kept in half floats).
func _ob_top(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2, z: float, kind: int, base: float, rk := -1.0,
		cw := 0.0) -> void:
	var code := float(WALL_ROW + kind + 8 * clampi(roundi(z * 10.0), 0, 200))
	_ob_wall.append_array(PackedFloat32Array([a0.x * k, b0.x * k, 0.0, a1.x * k, a0.y * k, b0.y * k, 0.0, a1.y * k,
		code, (b1.x - b0.x) * k, (b1.y - b0.y) * k, cw]))
	_ob_wkey.append(base + (rk if rk >= 0.0 else 0.004 + z * 0.0005))


func _ob_row(o: Vector2, ex: Vector2, ey: Vector2, cd: Color, key: float) -> void:
	_ob_wall.append_array(PackedFloat32Array([ex.x, ey.x, 0.0, o.x, ex.y, ey.y, 0.0, o.y, cd.r, cd.g, cd.b, cd.a]))
	_ob_wkey.append(key)


## The sorted MultiMesh and its node, the rubble and the pieces above the ground (the oblique view, High).
func _make_ob_nodes(mat: ShaderMaterial) -> void:
	BoardView.apply(mat)
	mat.set_shader_parameter("ob_ppm", k)
	mat.set_shader_parameter("ob_timber", 1.0 if _timber else 0.0)
	mat.set_shader_parameter("ob_wall_cul", 4.0 if _fort else float(culture))   # (a West fort: the Spanish colonial palette, as its models)
	mat.set_shader_parameter("ob_fort", Vector2(1.0 if _fort else 0.0, float(_rings[0][2]) if _fort and not _rings.is_empty() else 6.0))
	KitOb.apply(mat, k)
	var rq := PackedFloat32Array([-1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0])
	var ri := 0
	for rn in ["rock_a", "rock_b", "rock_c"]:
		for tw in [false, true]:
			var qi := KitOb.index(rn, tw)
			if qi >= 0 and ri < 6:
				rq[ri] = float(qi)
				ri += 1
	mat.set_shader_parameter("ob_rockq", PackedVector4Array([Vector4(rq[0], rq[1], rq[2], rq[3]), Vector4(rq[4], rq[5], rq[6], rq[7])]))
	ob_mat = mat
	_rubble_node = _RubbleDraw.new()
	_rubble_node.kit = self
	add_child(_rubble_node)
	BoardView.lift_node(_rubble_node)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = _make_quad()
	ob_mm = mm
	_ob_fill()
	var up := BoardView.lift_max + 60.0 * k
	mm.custom_aabb = AABB(Vector3(-50, -50 - up, -1), Vector3(sim.field_w / 1024.0 * k + 100, sim.field_h / 1024.0 * k + 100 + up, 2))
	_mmi = MultiMeshInstance2D.new()
	_mmi.multimesh = mm
	_mmi.material = mat
	add_child(_mmi)


## The 3D view (game/view3d.gd): the sorted MultiMesh's rows as they are, with every sprite piece's render re-picked for a camera
## turned cam_yaw_deg (the sheet's yaws relative to the camera: a piece at world yaw Y is its render at Y - the camera's yaw);
## `ob_rev` counts the changes to the rows (a gate's state, a fallen house, the rubble) so the view copies them again.
var ob_rev := 0
var _ob_lm: Array = []     # the landmark rows: [row index in _ob_wall, piece name, yaw degrees, the piece's origin (m), yaw (rad), scale]


func ob_buffer_3d(cam_yaw_deg: float) -> PackedFloat32Array:
	if ob_mm == null:
		return PackedFloat32Array()
	var buf := ob_mm.buffer
	for i in i_piece.size():
		var sl := _ob_slot[i] if i < _ob_slot.size() else -1
		if sl < 0 or fallen(i) or _ob_sprite(i) < 0:
			continue
		var yaw := rad_to_deg(atan2(-i_e[i].y, i_e[i].x)) - cam_yaw_deg
		var q := KitOb.index_yaw(Atlas.NAMES[i_piece[i]], yaw)
		if q >= 0:
			buf[sl * 12 + 8] = float(KitOb.BASE + q)
	for lm in _ob_lm:
		var w: int = lm[0]
		var sl2 := _ob_wslot[w] if w < _ob_wslot.size() else -1
		if sl2 < 0 or w >= _ob_nwall:
			continue   # (a landmark's card keeps the sprite _ob_landmarks gave it, as it always has)
		var q2 := KitOb.index_yaw(str(lm[1]), float(lm[2]) - cam_yaw_deg)
		if q2 >= 0:
			buf[sl2 * 12 + 8] = float(KitOb.BASE + q2)
	return buf


## The sorted MultiMesh's rows from _ob_order (the pieces from their instances, the walls and landmarks from _ob_wall).
func _ob_fill() -> void:
	ob_rev += 1
	ob_mm.instance_count = _ob_order.size()
	var buf := PackedFloat32Array()
	buf.resize(_ob_order.size() * 12)
	for s2 in _ob_order.size():
		var it: Array = _ob_order[s2]
		if int(it[0]) == 0:
			_write(buf, int(it[1]), s2 * 12)
			_ob_fix(buf, int(it[1]), s2 * 12)
		else:
			for f in 12:
				buf[s2 * 12 + f] = _ob_wall[int(it[1]) * 12 + f]
	if not buf.is_empty():
		ob_mm.buffer = buf


## Seeing inside (the oblique view, High): a wall stretch whose face toward the camera hides men within FADE_BEHIND
## metres behind it fades to 55 % alpha (over 0.3 s) while the camera is zoomed past FADE_ZOOM; the targets are looked
## at every FADE_FRAMES frames, a moving fade written into the stretch's rows every frame (custom.w; the occluder pass
## shares the MultiMesh, so the men behind see the fade too). `view` the board rect on the screen (px), `side` the
## viewer's (a unit hidden from it does not count). Called every frame by the battle.
func ob_fade_update(zoom: float, view: Rect2, side: int) -> void:
	if ob_mm == null or _ob_seg.is_empty() or _fort:
		return   # (the West fort's rows carry their flags in custom.w: they never fade)
	var ms := Time.get_ticks_msec()
	var dt := clampf(float(ms - _fade_ms) / 1000.0, 0.0, 0.1) if _fade_ms != 0 else 0.0
	_fade_ms = ms
	_fade_frame += 1
	if _fade_frame >= FADE_FRAMES:
		_fade_frame = 0
		var on := zoom > FADE_ZOOM and not _no_fade
		var boxes: Array = []
		if on:
			for u in sim.n_units:
				if sim.u_alive[u] <= 0 or sim.u_wall[u] > 0 or sim.hidden_from(u, side):
					continue
				boxes.append(Rect2(Vector2(sim.u_minx[u], sim.u_miny[u]) / 1024.0,
					Vector2(sim.u_maxx[u] - sim.u_minx[u], sim.u_maxy[u] - sim.u_miny[u]) / 1024.0))
		var vw := view.grow(30.0 * k)
		for si in _ob_seg.size():
			var want := 0
			if on and not boxes.is_empty():
				var sg: Array = _ob_seg[si]
				var a: Vector2 = sg[0]
				var b: Vector2 = sg[1]
				var outw: Vector2 = sg[2]
				if absf(outw.y) > 0.3 and vw.has_point(BoardView.to_board((a + b) * 0.5 * k)):
					want = 1 if _seg_hides(a, b, -outw if outw.y > 0.0 else outw, float(sg[3]), boxes) else 0
			if want != _seg_want[si]:
				_seg_want[si] = want
				if not _fade_live.has(si):
					_fade_live.append(si)
	var q := _fade_live.size() - 1
	while q >= 0:
		var si := _fade_live[q]
		var f := move_toward(_seg_fade[si], float(_seg_want[si]), dt / 0.3)
		_seg_fade[si] = f
		var sg: Array = _ob_seg[si]
		for w in range(int(sg[4]), int(sg[4]) + int(sg[5])):
			ob_mm.set_instance_custom_data(_ob_wslot[w], Color(_ob_wall[w * 12 + 8], _ob_wall[w * 12 + 9],
				_ob_wall[w * 12 + 10], f))
		if f == float(_seg_want[si]):
			_fade_live.remove_at(q)
		q -= 1


## Whether a unit box (metres) reaches the ground behind the stretch a -> b (`behind` the unit normal away from the
## camera's face, thickness t): along the stretch (2 m beyond its ends), from the far face to FADE_BEHIND past it.
func _seg_hides(a: Vector2, b: Vector2, behind: Vector2, t: float, boxes: Array) -> bool:
	var l := a.distance_to(b)
	if l < 0.1:
		return false
	var d := (b - a) / l
	var reach := Rect2(a, Vector2.ZERO).expand(b).expand(a + behind * (t * 0.5 + FADE_BEHIND)).expand(
		b + behind * (t * 0.5 + FADE_BEHIND)).grow(2.0)
	for bx: Rect2 in boxes:
		if not reach.intersects(bx):
			continue
		for j in 3:
			for i in 3:
				var q := bx.position + bx.size * Vector2(i * 0.5, j * 0.5) - a
				var s := q.dot(d)
				var dp := q.dot(behind)
				if s > -2.0 and s < l + 2.0 and dp > t * 0.5 - 1.0 and dp < t * 0.5 + FADE_BEHIND:
					return true
	return false


## The oblique kit (game/kit_ob.gd): a piece's row carries its footprint's centre and scale, not the top-down quad.
func _ob_fix(buf: PackedFloat32Array, i: int, o: int) -> void:
	var q := _ob_sprite(i)
	if q < 0 or fallen(i):
		return
	# (The sprite is the piece at its own size: scaled by the instance's scale along the piece's x, its width.)
	var sc := i_sx[i]
	var c := i_pos[i] * k
	buf[o + 8] = float(KitOb.BASE + q)
	buf[o] = sc
	buf[o + 1] = 0.0
	buf[o + 3] = c.x
	buf[o + 4] = 0.0
	buf[o + 5] = sc
	buf[o + 7] = c.y


## Rewrite instance i's row in the sorted MultiMesh (a gate's state, a fallen building).
func _ob_put(i: int) -> void:
	var sl := _ob_slot[i] if i < _ob_slot.size() else -1
	if sl < 0:
		return
	ob_rev += 1
	var buf := PackedFloat32Array()
	buf.resize(12)
	_write(buf, i, 0)
	_ob_fix(buf, i, 0)
	ob_mm.set_instance_transform_2d(sl, Transform2D(Vector2(buf[0], buf[4]), Vector2(buf[1], buf[5]), Vector2(buf[3], buf[7])))
	ob_mm.set_instance_custom_data(sl, Color(buf[8], buf[9], buf[10], buf[11]))


## A MultiMesh of the instances [a, b).
func _make_mm(a: int, b: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = _make_quad()
	mm.instance_count = b - a
	var buf := PackedFloat32Array()
	buf.resize((b - a) * 12)
	for i in range(a, b):
		_write(buf, i, (i - a) * 12)
	mm.buffer = buf
	mm.custom_aabb = AABB(Vector3(-50, -50, -1), Vector3(sim.field_w / 1024.0 * k + 100, sim.field_h / 1024.0 * k + 100, 2))
	return mm


func _write(buf: PackedFloat32Array, i: int, o := -1) -> void:
	var p := i_piece[i]
	var xf := _xform(i, p)
	if fallen(i):
		xf = Transform2D(Vector2.ZERO, Vector2.ZERO, xf.origin)  # (a fallen building: its rubble is drawn instead)
	if o < 0:
		o = i * 12
	buf[o] = xf.x.x
	buf[o + 1] = xf.y.x
	buf[o + 2] = 0.0
	buf[o + 3] = xf.origin.x
	buf[o + 4] = xf.x.y
	buf[o + 5] = xf.y.y
	buf[o + 6] = 0.0
	buf[o + 7] = xf.origin.y
	buf[o + 8] = float(p)
	buf[o + 9] = i_e[i].angle()
	buf[o + 10] = float(i_cul[i])
	buf[o + 11] = i_flash[i]


static func _make_quad() -> ArrayMesh:
	var verts := PackedVector2Array([Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)])
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


# --------------------------------------------------------------- per tick ----

## The Low path (the pre-lit atlas drawn by _LowDraw, no rows): Graphics Low, but never in the 3D view, which places the
## oblique rows in 3D on every graphics setting (game/view3d.gd; on Low its lamp casts no shadows).
func _want_low() -> bool:
	return Quality.is_low() and not BoardView.v3d


## Gates: the piece follows the state (closed / open / broken), a flash while struck; a gate
## breaking re-bakes its shadow. Also follows a Graphics quality switch.
func refresh() -> void:
	if i_piece.is_empty():
		return
	if _want_low() != low:
		low = not low
		_make_nodes()
		return
	var changed := false
	var gates: Array = lay.get("gates", [])
	for g in mini(gates.size(), sim.n_gates):
		var st: int = sim.g_state[g]
		var hit := 1 if sim.tick - sim.g_hit_t[g] < 4 else 0
		if st == _gate_state[g] and hit == _gate_hit[g]:
			continue
		var i := _gate_inst[g]
		var broke := st != _gate_state[g]
		_gate_state[g] = st
		_gate_hit[g] = hit
		i_piece[i] = _name_idx[_gate_name(st)]
		i_flash[i] = 1.0 if hit != 0 else 0.0
		changed = true
		if BoardView.oblique and (ob_mm != null or _low_node != null) and g < _gate_rows.size() and not (_gate_rows[g] as Array).is_empty():
			# The gate is rows (_ob_gate_rows): a new state builds them again, a hit only turns their flash.
			if broke:
				ob_regate = true
			else:
				_ob_gate_flash(g, hit)
		elif ob_mm != null:
			_ob_put(i)
		elif _mm != null:
			var buf := PackedFloat32Array()
			buf.resize(12)
			_write(buf, i, 0)
			var mi := i - strip_at   # (gates stand over the wall: in the second multimesh)
			_mm.set_instance_transform_2d(mi, Transform2D(Vector2(buf[0], buf[4]), Vector2(buf[1], buf[5]), Vector2(buf[3], buf[7])))
			_mm.set_instance_custom_data(mi, Color(buf[8], buf[9], buf[10], buf[11]))
		if broke and _shadow != null:
			_shadow.rebake_instance(i)
	if ob_regate:
		ob_regate = false
		_ob_sort()
		if ob_mm != null:
			_ob_fill()
	if sim.rub_n != _rub_seen:
		_rubble_changed()
		changed = true
	if changed and _low_node != null:
		_low_node.queue_redraw()


## A struck gate's rows flash (custom.w = the row's flag + the flash); Low redraws them from the buffer.
func _ob_gate_flash(g: int, hit: int) -> void:
	if g >= _gate_rows.size() or (_gate_rows[g] as Array).size() < 2:
		return
	var w0: int = _gate_rows[g][0]
	for w in range(w0, w0 + int(_gate_rows[g][1])):
		var cw: float = _ob_wall[w * 12 + 11]
		var base_cw := (DOOR_ROW if cw > 4.5 else GATE_ROW)
		_ob_wall[w * 12 + 11] = base_cw + float(hit)
		if ob_mm != null and w < _ob_wslot.size() and _ob_wslot[w] >= 0:
			ob_mm.set_instance_custom_data(_ob_wslot[w], Color(_ob_wall[w * 12 + 8], _ob_wall[w * 12 + 9], _ob_wall[w * 12 + 10],
				base_cw + float(hit)))


# ------------------------------------------------------------- destruction ----

## Instance i draws a building that has fallen (sim.ob_state).
func fallen(i: int) -> bool:
	var sk := i_stk[i] if i < i_stk.size() else -1
	if sk >= 0:
		return sk < sim.ob_state.size() and sim.ob_state[sk] != 0   # (a stake palisade's stretch the sim brought down)
	var b := i_bld[i] if i < i_bld.size() else -1
	if b <= -2:
		return _tower_down(-2 - b)   # (a wall tower, 2026-11-07)
	return b >= 0 and b < sim.ob_state.size() and sim.ob_state[b] != 0


## Wall tower t (BattleSim.tw_*) has fallen.
func _tower_down(t: int) -> bool:
	return t >= 0 and t < sim.tw_state.size() and sim.tw_state[t] != 0


## A stretch was breached or a building fell: the rubble cells again, the fallen buildings' pieces
## hidden, the shadow under them baked again (High).
func _rubble_changed() -> void:
	_rub_seen = sim.rub_n
	_rubble_cells = CityDraw.rubble_cells(sim)
	if _rubble_node != null:
		_rubble_node.queue_redraw()
	if BoardView.oblique and not _rings.is_empty() and (ob_mm != null or _low_node != null):
		# The oblique walls are cut at the breach (end caps), the rubble lying in the gap: the rows again.
		_ob_sort()
		if ob_mm != null:
			_ob_fill()
	var box := Rect2()
	var have := false
	for i in i_piece.size():
		if not fallen(i):
			continue
		if ob_mm != null:
			_ob_put(i)
		elif _mm != null:
			var buf := PackedFloat32Array()
			buf.resize(12)
			_write(buf, i, 0)
			var mm: MultiMesh = _mm_a if i < strip_at and _mm_a != null else _mm
			var mi := i if mm == _mm_a else i - strip_at
			if mi >= 0 and mi < mm.instance_count:
				mm.set_instance_transform_2d(mi, Transform2D(Vector2(buf[0], buf[4]), Vector2(buf[1], buf[5]), Vector2(buf[3], buf[7])))
	for c in _rubble_cells:
		var r := Rect2(Vector2(c % sim.ob_w, c / sim.ob_w) * 2.0, Vector2(2, 2))
		box = r if not have else box.merge(r)
		have = true
	if have and _shadow != null:
		_shadow.rebake_rect(box)


## Rubble (destruction): the breached stretches and fallen buildings, over the wall strip and the
## houses before it, under the gates and towers (High; the Low path draws it in _LowDraw).
class _RubbleDraw extends Node2D:
	var kit

	func _draw() -> void:
		kit.CityDraw.draw_sea_passage(self, kit.sim, float(kit.k), Vector2.ZERO)  # (amphibious units: the sea gate's channel)
		if not kit._rubble_cells.is_empty():
			var up: float = float(kit.k) * kit.BoardView.OBLIQUE_SIN / kit.BoardView.OBLIQUE_COS if kit.BoardView.oblique else 0.0
			kit.CityDraw.draw_rubble(self, kit.sim, kit._rubble_cells, float(kit.k), Vector2.ZERO, false, up)


## The garden fences from above (the top view): a soft shadow to the lower right, the rails, a post every 2 m.
class _FenceDraw extends Node2D:
	var kit

	func _draw() -> void:
		var kk := float(kit.k)
		var rail := Color(0.55, 0.47, 0.37)
		var post := Color(0.33, 0.26, 0.19)
		for f in kit.fence_runs():
			var a: Vector2 = f[0] * kk
			var b: Vector2 = f[1] * kk
			draw_line(a + Vector2(0.45, 0.45) * kk, b + Vector2(0.45, 0.45) * kk, Color(0, 0, 0, 0.22), maxf(0.35 * kk, 1.0))
			draw_line(a, b, rail, maxf(0.14 * kk, 1.0))
			var l := a.distance_to(b)
			var n := maxi(int(round(l / (2.0 * kk))), 1)
			for i in n + 1:
				var p := a.lerp(b, float(i) / float(n))
				draw_rect(Rect2(p - Vector2(0.14, 0.14) * kk, Vector2(0.28, 0.28) * kk), post)


## The town plan's landmark pieces (game/city_draw.gd draw_pieces), drawn once.
class _PieceDraw extends Node2D:
	var kit

	func _draw() -> void:
		CityDraw.draw_pieces(self, kit.lay, float(kit.k), Vector2.ZERO)


## The Low path: no shader, no shadow layer; pre-lit 4 px/m atlas, culture tint by modulate.
class _LowDraw extends Node2D:
	var kit
	var strip_mesh: ArrayMesh

	func _draw() -> void:
		if kit.BoardView.oblique:
			_draw_ob()
			return
		var lowk: float = float(kit.Atlas.LOW_PPM) / float(kit.Atlas.PPM)
		var n: int = kit.i_piece.size()
		for i in n + 1:
			if i == kit.strip_at and strip_mesh != null:
				draw_set_transform_matrix(Transform2D.IDENTITY)
				var st: Vector3 = kit.STONE_TINT[kit.culture]
				draw_mesh(strip_mesh, kit.TEX_S_LOW, Transform2D.IDENTITY, Color(st.x, st.y, st.z))
			if i == kit.strip_at:
				draw_set_transform_matrix(Transform2D.IDENTITY)
				kit.CityDraw.draw_sea_passage(self, kit.sim, float(kit.k), Vector2.ZERO)  # (the sea gate's channel)
			if i == kit.strip_at and not kit._rubble_cells.is_empty():
				draw_set_transform_matrix(Transform2D.IDENTITY)
				kit.CityDraw.draw_rubble(self, kit.sim, kit._rubble_cells, float(kit.k), Vector2.ZERO, true)
			if i == n:
				break
			if kit.fallen(i):
				continue
			var p: int = kit.i_piece[i]
			var an: Array = kit.Atlas.ANCHOR[p]
			var r: Array = kit.Atlas.RECT[p]
			var e: Vector2 = kit.i_e[i]
			var dn := Vector2(-e.y, e.x)
			var sx: float = kit.i_sx[i]
			var sy: float = kit.i_sy[i]
			var w: float = float(an[2]) * sx * float(kit.k)
			var h: float = float(an[3]) * sy * float(kit.k)
			var o: Vector2 = (kit.i_pos[i] + e * (float(an[0]) * sx) + dn * (float(an[1]) * sy)) * float(kit.k)
			draw_set_transform_matrix(Transform2D(e, dn, o))
			var cu: int = kit.i_cul[i] & 7
			var tint: Vector3 = kit.STONE_TINT[cu]
			var c := Color(tint.x, tint.y, tint.z)
			if kit.i_cul[i] >= 8:
				c *= Color(0.8, 0.82, 0.86)   # (palm thatch)
			if kit.roofy[p] != 0:
				var rr: Vector3 = kit.PAL_R[cu] / kit.PAL_R[0]
				c = Color(1, 1, 1).lerp(Color(rr.x, rr.y, rr.z), 0.7)
			var col := c
			if kit.i_flash[i] > 0.0:
				c = col.lerp(Color(1.0, 0.62, 0.25), 0.45)
			draw_texture_rect_region(kit.TEX_LOW, Rect2(-w * 0.5, -h * 0.5, w, h),
				Rect2(float(r[0]) * lowk, float(r[1]) * lowk, float(r[2]) * lowk, float(r[3]) * lowk), c)

	## The oblique view on Low: the pieces stood up and the wall rows as flat-shaded quads, in the sorted order,
	## drawn straight on the board (this node has no material).
	func _draw_ob() -> void:
		var lowk: float = float(kit.Atlas.LOW_PPM) / float(kit.Atlas.PPM)
		var stone: Vector3 = kit.STONE_TINT[kit.culture]
		var sc := Color(0.62 * stone.x, 0.58 * stone.y, 0.52 * stone.z) if not kit._timber else Color(0.45, 0.33, 0.22)
		if not kit._rubble_cells.is_empty():
			# (Third pass of cover, 2026-11-06: the rubble heaped to its cover height under everything standing.)
			draw_set_transform_matrix(Transform2D.IDENTITY)
			kit.CityDraw.draw_rubble_ob(self, kit.sim, kit._rubble_cells, float(kit.k))
		for it in kit._ob_order:
			if int(it[0]) == 1:
				if int(it[1]) < kit._ob_nwall:
					draw_set_transform_matrix(Transform2D.IDENTITY)
					_wall_row(int(it[1]) * 12, sc)
				continue
			var i := int(it[1])
			if kit.fallen(i):
				continue
			var p: int = kit.i_piece[i]
			var q: int = kit._ob_sprite(i)
			if q >= 0:
				# The oblique kit sheet's pre-lit pass (4 px/m: the rect halved), its anchor at the footprint's centre.
				var r2: Array = kit.KitOb.px(q)
				var sc2: float = kit.i_sx[i] * float(kit.k) / kit.KitOb.ppm
				var cu2: int = kit.i_cul[i] & 7
				var t2: Vector3 = kit.STONE_TINT[cu2]
				draw_set_transform_matrix(Transform2D(0.0, Vector2(sc2, sc2), 0.0, kit.BoardView.to_board(kit.i_pos[i] * float(kit.k))))
				draw_texture_rect_region(kit.KitOb.low, Rect2(-float(r2[4]), -float(r2[5]), float(r2[2]), float(r2[3])),
					Rect2(float(r2[0]) * 0.5, float(r2[1]) * 0.5, float(r2[2]) * 0.5, float(r2[3]) * 0.5), Color(t2.x, t2.y, t2.z))
				continue
			var an: Array = kit.Atlas.ANCHOR[p]
			var r: Array = kit.Atlas.RECT[p]
			var e: Vector2 = kit.i_e[i]
			var dn := Vector2(-e.y, e.x)
			var w: float = float(an[2]) * kit.i_sx[i] * float(kit.k)
			var h: float = float(an[3]) * kit.i_sy[i] * float(kit.k)
			var og: Vector2 = kit._ob_ground(i)
			var hb := 0.5 * (absf(e.y) * w + absf(dn.y) * h)
			draw_set_transform_matrix(Transform2D(e, dn, kit.BoardView.to_board(og) - Vector2(0, hb)))
			var cu: int = kit.i_cul[i] & 7
			var tint: Vector3 = kit.STONE_TINT[cu]
			var c := Color(tint.x, tint.y, tint.z)
			if kit.i_cul[i] >= 8:
				c *= Color(0.8, 0.82, 0.86)   # (palm thatch)
			if kit.roofy[p] != 0:
				var rr: Vector3 = kit.PAL_R[cu] / kit.PAL_R[0]
				c = Color(1, 1, 1).lerp(Color(rr.x, rr.y, rr.z), 0.7)
			draw_texture_rect_region(kit.TEX_LOW, Rect2(-w * 0.5, -h * 0.5, w, h),
				Rect2(float(r[0]) * lowk, float(r[1]) * lowk, float(r[2]) * lowk, float(r[3]) * lowk), c)
		draw_set_transform_matrix(Transform2D.IDENTITY)

	## A wall row flat-shaded (the same geometry as the High path's: game/battlekit.gdshader), the merlons a solid band.
	func _wall_row(o: int, sc: Color) -> void:
		var wb: PackedFloat32Array = kit._ob_wall
		var c := int(wb[o + 8]) - int(kit.WALL_ROW)
		var z := float(c / 8) * 0.1
		var kind := c % 8
		var gw: float = wb[o + 11]
		var gate := gw > 2.5   # (a gate piece's or a square tower's row: GATE_ROW / DOOR_ROW + the struck flash)
		if kit._timber and not gate:
			_timber_row(o, z, kind)
			return
		if gw > 1.5 and not gate:
			_stair_row(o, z, kind, sc)
			return
		var pa := Vector2(wb[o], wb[o + 4])
		var pb := Vector2(wb[o + 1], wb[o + 5])
		var bv = kit.BoardView
		var col := sc
		var poly: PackedVector2Array
		if kind <= kit.WK_CAP:
			var z1: float = wb[o + 7]
			poly = PackedVector2Array([bv.to_board(pa, z1), bv.to_board(pb, z1), bv.to_board(pb, z), bv.to_board(pa, z)])
			var dd := (pb - pa).normalized()
			# (the face's normal (dd.y, -dd.x) against the key light from the north-west)
			col = sc * (0.78 + 0.32 * (0.5 + 0.5 * (dd.y * -0.74 - dd.x * -0.67)))
			if kind == kit.WK_IN or kind == kit.WK_STEP:
				col = col.darkened(0.12)
		else:
			var pa2 := Vector2(wb[o + 3], wb[o + 7])
			var pb2 := pb + Vector2(wb[o + 9], wb[o + 10])
			poly = PackedVector2Array([bv.to_board(pa, z), bv.to_board(pb, z), bv.to_board(pb2, z), bv.to_board(pa2, z)])
			col = sc * (0.72 if kind == kit.WK_WALK else (0.62 if kind == kit.WK_RAMP else 1.05))
		col.a = 1.0
		if gate:
			if gw > 4.5:   # (a door's planks, or the passage floor)
				var dc := Color(0.45, 0.33, 0.22) if kit._timber else Color(0.40, 0.27, 0.15)
				col = (sc * 0.6 if kind == kit.WK_RAMP else dc * (0.85 if kind == kit.WK_WALK else col.v / maxf(sc.v, 0.01)))
				col.a = 1.0
			col = col.lerp(Color(1.0, 0.62, 0.25), (gw - (5.0 if gw > 4.5 else 3.0)) * 0.45)
			col.a = 1.0
		# (An edge-on face or a bevel's corner has no area: the triangulation would fail.)
		var q := PackedVector2Array()
		for v in poly:
			if q.is_empty() or q[q.size() - 1].distance_squared_to(v) > 0.0001:
				q.append(v)
		if q.size() > 2 and q[0].distance_squared_to(q[q.size() - 1]) <= 0.0001:
			q.remove_at(q.size() - 1)
		if q.size() < 3:
			return
		var area := 0.0
		for v in q.size():
			var v2 := (v + 1) % q.size()
			area += q[v].x * q[v2].y - q[v2].x * q[v].y
		if absf(area) < 0.5:
			return
		draw_colored_polygon(q, col)

	## A stone stair's row on Low (the High path's battlekit.gdshader ob_stair_col, flat-shaded): the treads a quad from
	## the ground at A up to z at B with a line at each step, a side a polygon with the steps' profile on top.
	func _stair_row(o: int, z: float, kind: int, sc: Color) -> void:
		var wb: PackedFloat32Array = kit._ob_wall
		var bv = kit.BoardView
		var pa := Vector2(wb[o], wb[o + 4])
		var pb := Vector2(wb[o + 1], wb[o + 5])
		if kind == kit.WK_WALK:
			var pa2 := Vector2(wb[o + 3], wb[o + 7])
			var pb2 := pb + Vector2(wb[o + 9], wb[o + 10])
			var n := maxi(roundi(z / kit.CityDraw.TREAD_RISE), 1)
			_quad(PackedVector2Array([bv.to_board(pa, 0.0), bv.to_board(pb, z), bv.to_board(pb2, z), bv.to_board(pa2, 0.0)]),
				sc * 0.98)
			var lc := sc * 0.66
			lc.a = 1.0
			for i in range(1, n):
				var f := float(i) / float(n)
				draw_line(bv.to_board(pa.lerp(pb, f), z * f), bv.to_board(pa2.lerp(pb2, f), z * f), lc, 1.0)
			return
		var z1: float = wb[o + 7]
		var n2 := maxi(roundi(z1 / kit.CityDraw.TREAD_RISE), 1)
		var rise := z1 / float(n2)
		var up_b: bool = wb[o + 9] > 0.0
		var g0: Vector2 = pa if up_b else pb   # (the foot's end)
		var g1: Vector2 = pb if up_b else pa
		var poly := PackedVector2Array([bv.to_board(g0, 0.0)])
		for i in n2:
			poly.append(bv.to_board(g0.lerp(g1, float(i) / float(n2)), rise * float(i + 1)))
			poly.append(bv.to_board(g0.lerp(g1, float(i + 1) / float(n2)), rise * float(i + 1)))
		poly.append(bv.to_board(g1, 0.0))
		var dd := (pb - pa).normalized()
		_quad(poly, sc * 0.94 * (0.78 + 0.32 * (0.5 + 0.5 * (dd.y * -0.74 - dd.x * -0.67))))

	## A stockade row on Low (the High path's battlekit.gdshader ob_timber_col, flat-shaded): the logs as one
	## polygon with a saw-tooth top, posts, rails and fences as thin quads, the platform and stairs as quads.
	func _timber_row(o: int, z: float, kind: int) -> void:
		var wb: PackedFloat32Array = kit._ob_wall
		var bv = kit.BoardView
		var kk := float(kit.k)
		var pa := Vector2(wb[o], wb[o + 4])
		var pb := Vector2(wb[o + 1], wb[o + 5])
		var wood := Color(0.45, 0.33, 0.22)
		var wood_d := Color(0.31, 0.23, 0.16)
		var plank := Color(0.56, 0.44, 0.30)
		if kind == kit.WK_WALK or kind == kit.WK_MTOP:
			var pa2 := Vector2(wb[o + 3], wb[o + 7])
			var pb2 := pb + Vector2(wb[o + 9], wb[o + 10])
			var za := 0.0 if kind == kit.WK_MTOP else z
			_quad(PackedVector2Array([bv.to_board(pa, za), bv.to_board(pb, z), bv.to_board(pb2, z), bv.to_board(pa2, za)]),
				plank * (0.85 if kind == kit.WK_WALK else 0.95))
			return
		var l := pa.distance_to(pb)
		if l < 0.5:
			return
		var dd := (pb - pa) / l
		var z1: float = wb[o + 7]
		var col := wood * (0.78 + 0.32 * (0.5 + 0.5 * (dd.y * -0.74 - dd.x * -0.67)))
		col.a = 1.0
		if kind == kit.WK_OUT or kind == kit.WK_MERLON:
			var poly := PackedVector2Array([bv.to_board(pa, 0.0)])
			var n := maxi(int(l / kk / 0.46), 1)
			for i in n + 1:
				var f := float(i) / float(n)
				poly.append(bv.to_board(pa.lerp(pb, f), z1 - (0.0 if i % 2 == 1 else 0.7)))
			poly.append(bv.to_board(pb, 0.0))
			_quad(poly, col)
			return
		if kind == kit.WK_CAP:
			_quad(PackedVector2Array([bv.to_board(pa, z1), bv.to_board(pb, z1), bv.to_board(pb, z), bv.to_board(pa, z)]), wood_d)
			return
		# Posts (and the joist, the rails) along the face at the High path's places.
		var step := 2.0 if kind == kit.WK_RAMP else float(kit.POST_STEP)
		var pw := (0.16 if kind == kit.WK_RAMP else (0.3 if kind == kit.WK_STEP else 0.18)) * kk
		var s0 := pa.dot(dd) / kk
		var s1 := pb.dot(dd) / kk
		var m := ceilf(s0 / step) * step
		while m < s1:
			var pc := pa + dd * (m - s0) * kk
			_quad(PackedVector2Array([bv.to_board(pc - dd * pw * 0.5, z1), bv.to_board(pc + dd * pw * 0.5, z1),
				bv.to_board(pc + dd * pw * 0.5, z), bv.to_board(pc - dd * pw * 0.5, z)]), wood_d)
			m += step
		var bands: Array = []
		if kind == kit.WK_STEP:
			bands = [[z1 - 0.3, z1]]
		elif kind == kit.WK_IN:
			bands = [[z1 - 0.13, z1], [z1 - 0.6, z1 - 0.5]]
		else:
			bands = [[0.4, 0.5], [z1 - 0.35, z1 - 0.25]]
		for bd in bands:
			_quad(PackedVector2Array([bv.to_board(pa, float(bd[1])), bv.to_board(pb, float(bd[1])), bv.to_board(pb, float(bd[0])),
				bv.to_board(pa, float(bd[0]))]), col)

	## A polygon with its degenerate points dropped (no "Invalid polygon").
	func _quad(poly: PackedVector2Array, col: Color) -> void:
		var q := PackedVector2Array()
		for v in poly:
			if q.is_empty() or q[q.size() - 1].distance_squared_to(v) > 0.0001:
				q.append(v)
		if q.size() > 2 and q[0].distance_squared_to(q[q.size() - 1]) <= 0.0001:
			q.remove_at(q.size() - 1)
		if q.size() < 3:
			return
		var area := 0.0
		for v in q.size():
			var v2 := (v + 1) % q.size()
			area += q[v].x * q[v2].y - q[v2].x * q[v].y
		if absf(area) < 0.5:
			return
		col.a = 1.0
		draw_colored_polygon(q, col)
