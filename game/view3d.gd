extends Node3D
## The 3D battle view, step one (2026-11-06; docs/design/art_pipeline.md "The 3D battle view, step one"; the owner: "go with the
## 3D view with painted sprites"). Chosen by the Battle view setting "3D" (`[video] battle_view = 3d`, BoardView.v3d). View only:
## it reads the sim and the 2D layers' built data and writes nothing back; lockstep and the hashes never see it.
##
## A Node3D scene in the battle's own viewport, under the HUD and the overlay (both stay 2D, on top):
## - the board: a mesh of the sim's heightfield at the fine lift field's 2 m nodes (the foam steps quantised as BoardView does),
##   shaded by the terrain shader's own body (game/terrain_body.gdshaderinc through game/terrain3d.gdshader: the painted board of
##   pass 2, the hills of pass 6, the resin water), lit by one lamp; the board a cut slab with foam layers on its four edges
##   (game/board_slab3d.gdshader) on a wooden table plane (game/table3d.gdshader);
## - one orthographic Camera3D placed every frame from the battle's Camera2D (its canvas transform: the point at the screen's centre
##   and the zoom) and BoardView's yaw and elevation, so the 2D overlay drawn through the board transform lies exactly on the 3D
##   ground (BoardView.to_board is this camera's projection of the ground);
## - one DirectionalLight3D standing in the room (the world lamp, 2026-11-06: fixed to the board, not the camera; at the battle's
##   opening yaw it is where the painted sprites' key is, the screen's upper left and the far side), its shadows on at Graphics
##   High (the camera's near and far fitted to the visible ground, which is the shadow's range for an orthographic camera);
##   ambient and tone mapping as the 3D spike set them (linear, lamp 1.0, ambient 0.42);
## - the trees as cards (the oblique kit sheet's tree sprites standing at their feet, game/trees3d.gdshader);
## - the kit (game/battlekit3d.gdshaderinc): the oblique view's wall rows (walls, gates, drums, stairs, the stockade, square towers
##   off the axes) as real geometry on the ground, its sheet pieces (houses, towers, gates, rocks, landmarks) as cards re-picked
##   from the sheet's renders for the camera's yaw (in 90 degree steps: they swap as the table turns); the siege gear and the ships
##   off the shore as solids (game/siege_gear_ob.gd's emitter), rebuilt when they change;
## - step two (2026-11-06): the houses, huts, the West town's buildings, the towers, the bastion, the props, the rocks and the
##   landmarks as meshes (game/kit3d.gd: the kit's own Blender models, low poly, their painted look baked), a MultiMesh per piece
##   kind at the pieces' places, turned with the table and casting shadows (_build_meshes); every gate and square tower as rows;
##   their cards are hidden; without assets/battlekit_ob/kit3d.res (or with --no-kit3d) the cards as step one;
## - the men as painted cards (game/soldiers3d.gdshaderinc) from the soldier layer's CPU-fed buffer as it is, their round bases flat
##   on the board under them, the missiles in flight in real height (game/projectiles3d.gdshaderinc).

const BoardView := preload("res://game/board_view.gd")
const Quality := preload("res://game/quality.gd")
const Ground2 := preload("res://game/ground2.gd")
const KitOb := preload("res://game/kit_ob.gd")
const TERRAIN_SHADER := preload("res://game/terrain3d.gdshader")
const Table3D := preload("res://game/table3d.gd")
const TREE_SHADER := preload("res://game/trees3d.gdshader")
const MEN_SHADER := preload("res://game/soldiers3d.gdshader")
const MEN_SHADER_CPU := preload("res://game/soldiers3d_cpu.gdshader")
const GHOST_SHADER := preload("res://game/soldiers3d_ghost.gdshader")
const MEN_SHADER_ANIM := preload("res://game/soldiers3d_anim.gdshader")           # the animation set's extra sheet pages (SpriteOb.enable_anim)
const MEN_SHADER_CPU_ANIM := preload("res://game/soldiers3d_cpu_anim.gdshader")
const GHOST_SHADER_ANIM := preload("res://game/soldiers3d_ghost_anim.gdshader")
const BASE_SHADER := preload("res://game/soldier_bases3d.gdshader")
const BASE_SHADER_CPU := preload("res://game/soldier_bases3d_cpu.gdshader")
const PR_SHADER := preload("res://game/projectiles3d.gdshader")
const PR_SHADER_CPU := preload("res://game/projectiles3d_cpu.gdshader")
const SpriteOb := preload("res://game/sprite_ob.gd")
const AnimPack := preload("res://game/anim_pack.gd")
const KIT_SHADER := preload("res://game/battlekit3d.gdshader")
const KIT_SHADER_CPU := preload("res://game/battlekit3d_cpu.gdshader")
const SOLID_SHADER := preload("res://game/solid3d.gdshader")
const CityDraw := preload("res://game/city_draw.gd")
const GroundPalette := preload("res://game/ground_palette.gd")
const BattleLook := preload("res://game/battle_look.gd")
const SoldierLayer := preload("res://game/soldier_layer.gd")
const Kit3D := preload("res://game/kit3d.gd")
const Town3D := preload("res://game/town3d.gd")
const BattleKit := preload("res://game/battlekit.gd")
const Fx3D := preload("res://game/fx3d.gd")
const Camp3D := preload("res://game/camp3d.gd")
const Bridge3D := preload("res://game/bridge3d.gd")
const Siege3D := preload("res://game/siege3d.gd")
const Fort3D := preload("res://game/fort3d.gd")
const Walls3D := preload("res://game/walls3d.gd")
const StakeHeap3D := preload("res://game/stake_heap3d.gd")
const Plants3D := preload("res://game/plants3d.gd")
const Figures3D := preload("res://game/figures3d.gd")
const Dress3D := preload("res://game/dress3d.gd")
const Weather3D := preload("res://game/weather3d.gd")
const Weather := preload("res://game/weather.gd")
const KIT_MESH_SHADER := preload("res://game/kit_mesh3d.gdshader")
const KitAtlas := preload("res://game/battlekit_atlas.gd")
const KitAtlas2 := preload("res://game/battlekit_atlas2.gd")
const MapGen := preload("res://sim/mapgen.gd")
## Rome's houses (the kit's own frame has no street side): their door turned to the open side (_street_flip).
const DOOR_PIECES := ["house_gable_s", "house_gable_m", "house_gable_l", "house_hip_s", "house_hip_m", "longhouse",
	"house_L", "hut_thatch", "house_flat_s", "house_flat_m"]

const AMBIENT := Table3D.AMBIENT
const LAMP := Table3D.LAMP
## The lamp at yaw 0 (the direction its light travels): from the screen's upper left and the far side, so shadows fall to the
## lower right as the 2D views' baked shadows do (the sprites' key light is the camera's upper left). The world lamp is this turned
## by the battle's opening yaw (lamp_yaw) and then stays: 50.3 degrees up, 38.7 degrees left of the opening camera's forward.
const LAMP_DIR := Table3D.LAMP_DIR
## The painted sprites' and the trees' screen-space key (x right, y down, z toward the viewer): the 2D kit's light_dir.
const PAINT_KEY := Vector3(-0.55, -0.50, 0.67)
## How much a figure's card is darkened on the side away from the lamp and lightened toward it when the table is turned
## (the paint's highlight is on the camera's left; at the opening yaw the term is 0): a gradient over a man's width.
const SIDE_K := 0.3
## The lamp's first shadow split, a share of the camera's near-far range (the ground in view, sync_camera).
const SHADOW_SPLIT := Table3D.SHADOW_SPLIT
var side_amt := SIDE_K           # (--v3d-side=K: a testing aid, 0 the paint as it is)
const SLAB_BELOW := Table3D.SLAB_BELOW          # metres of board under its lowest ground
const TABLE_BELOW := Table3D.TABLE_BELOW        # the table just under the slab's foot
const MESH_MAX_VERTS := 200000   # the board mesh's budget (a coarser stride past it)

var battle: Node
var sim
var ppm := 10.0
var cam: Camera3D
var lamp: DirectionalLight3D
var env: Environment
var terrain_mi: MeshInstance3D
var ground_near: Node3D             # the board's tiles in their full form (drawn in place of terrain_mi), or null
var ground_far: Node3D              # ... in their far form (every second node), or null
var ground_whole: MeshInstance3D    # the far form in one mesh (past GROUND_T_WHOLE), or null
const GROUND_T_WHOLE := 180.0
const GROUND_TILE_N := 48         # cells a tile's side
var terrain_sh_mi: MeshInstance3D    # the board's shadow caster (coarse, lowered), or null
const GROUND_T_FAR := 50.0       # cam_size above: the board's far form
const GROUND_SH_STEP := 4
const GROUND_SH_DROP := 0.6
var terrain_mat: ShaderMaterial
var table_mi: MeshInstance3D
var slab_mi: MeshInstance3D
var tree_mmi: MultiMeshInstance3D
var tree_mat: ShaderMaterial
var shadows := true
var view_rect := Rect2()         # the ground in view (m, a square round the camera's target that holds it: the telemetry's counts)
var splits_auto := true          # the lamp's splits by the zoom (sync_camera); false under the --v3d-splits= testing aid
const SPLITS_ONE_OVER := 45.0    # cam_size above: one shadow map, not two splits
## The world lamp's yaw (BoardView.yaw at the first frame: the battle's opening yaw), latched once; -1000 until then.
var lamp_yaw := -1000.0
## The kit materials' and the trees' own light_dir as built (the kit's walls are lit by it in world space, the trees' sheet
## normals in screen space): turned with the lamp.
var _kit_ld: Array = []          # [ShaderMaterial, its light_dir]
var _tree_ld := PAINT_KEY
var ground_lo := 0.0             # the board's lowest / highest ground (3D y, metres)
var ground_hi := 0.0
var field_m := Vector2(100.0, 100.0)
var build_ms := 0.0
## Card materials whose camera terms follow the camera (the cards are built from the camera's axes in the vertex stage, also in the
## shadow pass, where the view is the lamp's).
var card_mats: Array[ShaderMaterial] = []
var cam_size := 100.0
var men_mmi: MultiMeshInstance3D
var men_mat: ShaderMaterial
var base_mmi: MultiMeshInstance3D
var base_mat: ShaderMaterial
## The ghost (G5): the viewer's own men's silhouette where the men's pass was hidden (stencil, High and the GPU path only).
var ghost_mmi: MultiMeshInstance3D
var ghost_mat: ShaderMaterial
var pr_mmi: MultiMeshInstance3D
var pr_mat: ShaderMaterial
## Materials whose interpolation (alpha, now) follows the soldier layer's every frame.
var tick_mats: Array[ShaderMaterial] = []
var kits: Array = []             # [kit node, MultiMeshInstance3D, its rev, its yaw sector] per kit with rows
var fx: Node3D                   # the flashes and the smoke (game/fx3d.gd)
var camp: Node3D                 # a fortified camp's breastwork, tents and fires (game/camp3d.gd), or null
var bridge: Node3D               # a river crossing's bridge (game/bridge3d.gd), or null (no bridge crossing)
var wx: Node3D                   # the weather: rain / snow volume, the lamp and the fog, the lightning (game/weather3d.gd)
var gear_mi: MeshInstance3D
var walls: Node3D                # the rings' wall towers and gate fronts as models (game/walls3d.gd), or null
var heaps: MeshInstance3D        # the fallen stake palisade stretches' stumps and heaps (game/stake_heap3d.gd), or null
var fort: Node3D                 # a West fort's garitas, gate and flag as models (game/fort3d.gd), or null
var figures: Node3D              # the men as 3D figures (game/figures3d.gd, --soldiers=model), or null (then the cards draw)
var plants: Node3D               # the plants as models (game/plants3d.gd), or null (then the cards draw)
var dress: Node3D                # the West towns' and forts' dressing (game/dress3d.gd), or null
var siege: Node3D                # the siege equipment as models (game/siege3d.gd), or null (then gear_mi draws the boxes)
var ship_mi: MeshInstance3D
var _gear_tick := -1
var _gear_sig := 0
var _ship_sig := -2
var _solid_mat: ShaderMaterial
## Step two: per kit with meshes {"kit", "mat", "mmis": piece -> MultiMeshInstance3D, "rev", "inst": instance indices drawn as
## meshes, "lm": landmark rows drawn as meshes}; the instances drawn as meshes in all (tests and the build line).
var kit_meshes: Array = []
var mesh_instances := 0
var mesh_mats: Array[ShaderMaterial] = []
## The drawn ground decals of the 2D views (the terrain layer's tracks and flock-square fields, the sea gate's channel, the
## breach and fallen-house rubble) painted once into an offscreen canvas over the whole field and laid on the board by its
## shader; painted again when the rubble changes.
var _gc_vp: SubViewport
var _gc_node: Node2D
var _gc_rub := -1
## Redraws of the canvas after its first paint (tests), and the wall-clock ms of the last one: a change of the rubble waits until
## GC_HOLD_MS have passed since that redraw (a bombardment breaches a wall every few frames; each redraw is a full-canvas render).
const GC_HOLD_MS := 2000
var gc_redraws := 0
var _gc_last_ms := -GC_HOLD_MS
## The self-check (as the soldier layer's probe): PROBE_FRAMES frames in, only the men are drawn into a small offscreen viewport
## round the biggest unit and the drawn pixels counted; none with men alive on the fine path (a texture read in the vertex
## stage, which some devices' WebGL does not do: Chrome on the Tab S7) switches the men, the bases, the missiles and the kit to
## the compatible shaders (the coarse grid) and remembers it for later battles (the soldier layer's pref "cpu").
## The ghost's strength, and the view height (m) it starts to fade from and is at GHOST_FAR_K of its strength at.
const GHOST_K := 0.35
const GHOST_NEAR_M := 150.0
const GHOST_FAR_M := 500.0
const GHOST_FAR_K := 0.3
const PROBE_LAYER := 1 << 19
const PROBE_PX := 128
const PROBE_FRAMES := 30
var _probe_frames := 0
var probe_drawn := -1


func setup(p_battle: Node, p_sim, p_ppm: float) -> void:
	var t0 := Time.get_ticks_usec()
	battle = p_battle
	sim = p_sim
	ppm = p_ppm
	process_priority = 1000   # after the battle's _process has moved the Camera2D
	field_m = Vector2(sim.field_w, sim.field_h) / 1024.0
	shadows = not Quality.is_low() and not ("--v3d-shadows=0" in OS.get_cmdline_user_args())
	if "--v3d-shadows=1" in OS.get_cmdline_user_args():
		shadows = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--v3d-side="):
			side_amt = float(a.get_slice("=", 1))
		elif a.begins_with("--v3d-splits="):
			splits_auto = false   # (the testing aid holds the lamp's splits, game/table3d.gd)
	_build_env()
	_build_board()
	_build_table()
	_build_trees()
	_build_plants()
	_build_men()
	_build_fx()
	if not battle.wx_spec.is_empty() and not Weather.is_clear(battle.wx_spec):
		wx = Weather3D.new()
		add_child(wx)
		wx.setup(self, battle.wx_spec)
	_build_kits()
	_build_plant_yards()
	dress = Dress3D.make(self)
	_build_camp()
	_build_bridge()
	_build_ground_canvas()
	if "--v3d-no-men" in OS.get_cmdline_user_args():
		for n in [men_mmi, base_mmi, pr_mmi]:
			if n != null:
				n.visible = false   # (testing aid: the board's own frame cost)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	add_child(cam)
	cam.make_current()
	sync_camera()
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	print("view3d: built in %.1f ms (board %d verts, %d trees, %d kit meshes, shadows %s)" % [build_ms,
		(terrain_mi.mesh as ArrayMesh).surface_get_array_len(0) if terrain_mi != null and terrain_mi.mesh != null else 0,
		tree_mmi.multimesh.instance_count if tree_mmi != null else 0, mesh_instances, "on" if shadows else "off"])


func _build_env() -> void:
	var r := Table3D.build_env(self, shadows)
	env = r["env"]
	lamp = r["lamp"]


# --------------------------------------------------------------------------------------------- the board

## The ground's height (3D y, metres above the base) at a fine node / a world point.
func _node_h(i: int, j: int, st: int) -> float:
	var nx := BoardView.fine_nx
	var ii := mini(i * st, nx - 1)
	var jj := mini(j * st, BoardView.fine_ny - 1)
	return BoardView.quant(BoardView.fine_l[jj * nx + ii]) / (ppm * BoardView.OBLIQUE_SIN)


func _build_board() -> void:
	var gx := 0
	var gy := 0
	var cell := 2.0
	var hs := PackedFloat32Array()
	if BoardView.fine:
		var st := 1
		var cap := MESH_MAX_VERTS / 4 if Quality.is_low() else MESH_MAX_VERTS
		while (BoardView.fine_nx / st + 1) * (BoardView.fine_ny / st + 1) > cap:
			st += 1
		gx = (BoardView.fine_nx - 1) / st + 1
		gy = (BoardView.fine_ny - 1) / st + 1
		cell = BoardView.fine_cell_px / ppm * st
		hs.resize(gx * gy)
		for j in gy:
			for i in gx:
				hs[j * gx + i] = _node_h(i, j, st)
	else:
		# The coarse grid (the compatible soldiers path, Graphics Low, a flat map): its bilinear lift sampled every 4 m.
		cell = 4.0
		gx = int(ceilf(field_m.x / cell)) + 1
		gy = int(ceilf(field_m.y / cell)) + 1
		hs.resize(gx * gy)
		for j in gy:
			for i in gx:
				var w := Vector2(minf(i * cell, field_m.x), minf(j * cell, field_m.y)) * ppm
				hs[j * gx + i] = BoardView.ground_m(w)
	ground_lo = 1e9
	ground_hi = -1e9
	for h in hs:
		ground_lo = minf(ground_lo, h)
		ground_hi = maxf(ground_hi, h)
	var am := _grid_mesh(hs, gx, gy, cell, 1, 0.0, 0, gx - 1, 0, gy - 1)
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = TERRAIN_SHADER
	var tl = battle.terrain
	if tl != null and tl.material_ref != null:
		copy_params(tl.material_ref, terrain_mat)
	BoardView.apply(terrain_mat)
	terrain_mat.set_shader_parameter("fake_lamp", 0.0 if shadows else 1.0)
	terrain_mat.set_shader_parameter("shade_k", 0.0)
	terrain_mat.set_shader_parameter("tufts_on", false)
	var cl = battle.city
	if cl != null:
		for ch in cl.get_children():
			if ch is Sprite2D and ch != cl.paths_node and (ch as Sprite2D).texture != null:
				var sp := ch as Sprite2D
				var tsz := sp.texture.get_size() * sp.scale
				terrain_mat.set_shader_parameter("street_tex", sp.texture)
				terrain_mat.set_shader_parameter("street_rect", Vector4(sp.position.x, sp.position.y, tsz.x, tsz.y))
				if sp.has_meta("g2"):
					# the ground pass (game/ground2.gd): the texture holds soft zone fields, the shader draws them
					var g2: Dictionary = sp.get_meta("g2")
					var pal_sand: Vector3 = terrain_mat.get_shader_parameter("sand_col") if terrain_mat.get_shader_parameter("sand_col") is Vector3 else Vector3(0.55, 0.49, 0.36)
					var stc: Vector3 = g2["street"]
					if float(g2["paved"]) < 0.5 and stc.x > 0.75:
						stc = stc.lerp(pal_sand * 1.35, 0.25)   # a West street takes a quarter of the palette's sand
					terrain_mat.set_shader_parameter("g2_streets", true)
					terrain_mat.set_shader_parameter("g2_fa", true)   # (the vegmap's A is the fields' code now: the streets come from this texture)
					terrain_mat.set_shader_parameter("street_tone", stc)
					terrain_mat.set_shader_parameter("yard_tone", g2["yard"])
					terrain_mat.set_shader_parameter("st_paved", float(g2["paved"]))
					terrain_mat.set_shader_parameter("plaza_m", g2["plaza"])
					terrain_mat.set_shader_parameter("g2_ramp_m", Ground2.RAMP_M)
				break
	terrain_mi = MeshInstance3D.new()
	terrain_mi.mesh = am
	terrain_mi.material_override = terrain_mat
	terrain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(terrain_mi)
	if gx > GROUND_TILE_N and gy > GROUND_TILE_N:
		# (2026-11-25) The board drawn as tiles of GROUND_TILE_N cells (each its own box: what is off the screen is culled), in its full
		# form or its far one (every second node, past GROUND_T_FAR); terrain_mi keeps the whole mesh, hidden. Its shadow caster is
		# one coarse mesh (every GROUND_SH_STEP-th node), GROUND_SH_DROP under the ground so it never shades the ground it stands
		# for: only a rise's shadow on what lies beyond.
		ground_near = Node3D.new()
		ground_near.name = "ground_near"
		add_child(ground_near)
		ground_far = Node3D.new()
		ground_far.name = "ground_far"
		ground_far.visible = false
		add_child(ground_far)
		for j0 in range(0, gy - 1, GROUND_TILE_N):
			for i0 in range(0, gx - 1, GROUND_TILE_N):
				var i1 := mini(i0 + GROUND_TILE_N, gx - 1)
				var j1 := mini(j0 + GROUND_TILE_N, gy - 1)
				for f in 2:
					var mi := MeshInstance3D.new()
					mi.mesh = _grid_mesh(hs, gx, gy, cell, 2 if f == 1 else 1, 0.0, i0, i1, j0, j1)
					mi.material_override = terrain_mat
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					(ground_far if f == 1 else ground_near).add_child(mi)
		ground_whole = MeshInstance3D.new()   # (the far form in one piece, past GROUND_T_WHOLE: every tile is in view there anyway)
		ground_whole.mesh = _grid_mesh(hs, gx, gy, cell, 2, 0.0, 0, gx - 1, 0, gy - 1)
		ground_whole.material_override = terrain_mat
		ground_whole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ground_whole.visible = false
		add_child(ground_whole)
		terrain_sh_mi = MeshInstance3D.new()
		terrain_sh_mi.mesh = _grid_mesh(hs, gx, gy, cell, GROUND_SH_STEP, GROUND_SH_DROP, 0, gx - 1, 0, gy - 1)
		terrain_sh_mi.material_override = terrain_mat
		terrain_sh_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		add_child(terrain_sh_mi)
		terrain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		terrain_mi.visible = false
	_build_slab(hs, gx, gy, cell)


## The board's ground as a mesh: the height grid `hs` (gx x gy nodes, `cell` metres apart), nodes i0..i1 x j0..j1 taken every `step`-th
## node (the last row and column always), `drop` metres lower.
func _grid_mesh(hs: PackedFloat32Array, gx: int, gy: int, cell: float, step: int, drop: float, i0: int, i1: int, j0: int, j1: int) -> ArrayMesh:
	var xs := PackedInt32Array()
	var ys := PackedInt32Array()
	for i in range(i0, i1 + 1, step):
		xs.append(i)
	if xs[xs.size() - 1] != i1:
		xs.append(i1)
	for j in range(j0, j1 + 1, step):
		ys.append(j)
	if ys[ys.size() - 1] != j1:
		ys.append(j1)
	var nx := xs.size()
	var ny := ys.size()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	verts.resize(nx * ny)
	norms.resize(nx * ny)
	for jj in ny:
		var j := ys[jj]
		for ii in nx:
			var i := xs[ii]
			var k := jj * nx + ii
			verts[k] = Vector3(minf(i * cell, field_m.x), hs[j * gx + i] - drop, minf(j * cell, field_m.y))
			var hl := hs[j * gx + maxi(i - 1, 0)]
			var hr := hs[j * gx + mini(i + 1, gx - 1)]
			var hu := hs[maxi(j - 1, 0) * gx + i]
			var hd := hs[mini(j + 1, gy - 1) * gx + i]
			norms[k] = Vector3(hl - hr, 2.0 * cell, hu - hd).normalized()
	idx.resize((nx - 1) * (ny - 1) * 6)
	var q := 0
	for j in ny - 1:
		for i in nx - 1:
			var a := j * nx + i
			idx[q] = a
			idx[q + 1] = a + 1
			idx[q + 2] = a + nx
			idx[q + 3] = a + 1
			idx[q + 4] = a + nx + 1
			idx[q + 5] = a + nx
			q += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am


## The board's form for the zoom (sync_camera): the far form past GROUND_T_FAR (with the town's hysteresis).
func _ground_zoom(cs: float) -> void:
	if ground_far == null:
		return
	var far := ground_far.visible or ground_whole.visible
	if far and cs < GROUND_T_FAR * (1.0 - TOWN_HYST):
		far = false
	elif not far and cs > GROUND_T_FAR * (1.0 + TOWN_HYST):
		far = true
	var whole := far and cs > GROUND_T_WHOLE
	ground_far.visible = far and not whole
	ground_whole.visible = whole
	ground_near.visible = not far


## The board's four cut edges: a strip from the ground at the edge down to the slab's foot (game/board_slab3d.gdshader paints the
## foam layers, the MDF base and the flock lip by height).
func _build_slab(hs: PackedFloat32Array, gx: int, gy: int, cell: float) -> void:
	var foot := ground_lo - SLAB_BELOW
	# (each edge: a run of ground points, its outward normal)
	var edges: Array = []
	var north: Array = []
	var south: Array = []
	for i in gx:
		north.append(Vector3(minf(i * cell, field_m.x), hs[i], 0.0))
		south.append(Vector3(minf(i * cell, field_m.x), hs[(gy - 1) * gx + i], field_m.y))
	var west: Array = []
	var east: Array = []
	for j in gy:
		west.append(Vector3(0.0, hs[j * gx], minf(j * cell, field_m.y)))
		east.append(Vector3(field_m.x, hs[j * gx + gx - 1], minf(j * cell, field_m.y)))
	edges.append([north, Vector3(0, 0, -1)])
	edges.append([south, Vector3(0, 0, 1)])
	edges.append([west, Vector3(-1, 0, 0)])
	edges.append([east, Vector3(1, 0, 0)])
	var flock = null
	var tl = battle.terrain
	if tl != null and tl.material_ref != null:
		var bc = tl.material_ref.get_shader_parameter("base_col")
		if bc is Vector3:
			flock = bc
	slab_mi = MeshInstance3D.new()
	slab_mi.mesh = Table3D.slab_mesh(edges, foot)
	slab_mi.material_override = Table3D.slab_material(BoardView.BAND_M * BoardView.exag, foot, flock)
	add_child(slab_mi)


func _build_table() -> void:
	table_mi = Table3D.table(Vector3(field_m.x * 0.5, ground_lo - SLAB_BELOW - TABLE_BELOW, field_m.y * 0.5),
		Vector4(0.0, 0.0, field_m.x, field_m.y), 6000.0)
	add_child(table_mi)


# --------------------------------------------------------------------------------------------- the men

## The men, their bases and the missiles: MultiMeshes the soldier layer fills from its CPU-fed buffers every tick
## (SoldierLayer.v3d_mm / v3d_pr_mm); the shaders read the fine lift field for the ground's height, or the coarse grid when the
## board is the grid (the compatible soldiers path: no texture read in the vertex stage).
func _build_men() -> void:
	var sl = battle.soldiers
	if sl == null:
		return
	var grid := not BoardView.fine
	# The animation set (SpriteOb): on at Graphics High wherever the texture path is allowed (BoardView.vtf_off false; a flat field draws its
	# men with the grid shaders and still has the set), off at Low and on the compatible path (forced with --soldiers=cpu, saved as the
	# preference, or fallen back at run time); --anim-pilot= forces either.
	if SpriteOb.want_anim(not BoardView.vtf_off, Quality.is_low()):
		if not SpriteOb.enable_anim() and AnimPack.wanted():
			AnimPack.fetch(_anim_fetched)   # (the web: the pages are a second download; the base frames until they land)
	else:
		SpriteOb.disable_anim()
	print("ANIM_SET %s pages=%d" % ["on" if SpriteOb.anim else "off", SpriteOb.anim_pages])   # (tools webcheck reads it)
	var aabb := AABB(Vector3(-60.0, ground_lo - 20.0, -60.0), Vector3(field_m.x + 120.0, ground_hi - ground_lo + 80.0, field_m.y + 120.0))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = card_quad()
	mm.instance_count = sl._n_inst
	mm.custom_aabb = aabb
	men_mat = ShaderMaterial.new()
	men_mat.shader = (MEN_SHADER_CPU_ANIM if SpriteOb.anim else MEN_SHADER_CPU) if grid else (MEN_SHADER_ANIM if SpriteOb.anim else MEN_SHADER)
	_men_params(men_mat, sl)
	men_mmi = MultiMeshInstance3D.new()
	men_mmi.multimesh = mm
	men_mmi.material_override = men_mat
	men_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(men_mmi)
	base_mat = ShaderMaterial.new()
	base_mat.shader = BASE_SHADER_CPU if grid else BASE_SHADER
	_men_params(base_mat, sl)
	base_mat.set_shader_parameter("low", 1.0 if Quality.is_low() else 0.0)
	base_mmi = MultiMeshInstance3D.new()
	base_mmi.multimesh = mm
	base_mmi.material_override = base_mat
	base_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(base_mmi)
	sl.v3d_mm = mm
	if not grid and not Quality.is_low() and sl.viewer_side >= 0 and not ("--ghost=0" in SoldierLayer._launch_args()):
		ghost_mat = ShaderMaterial.new()
		ghost_mat.shader = GHOST_SHADER_ANIM if SpriteOb.anim else GHOST_SHADER
		_men_params(ghost_mat, sl)
		ghost_mat.set_shader_parameter("own_side", float(sl.viewer_side & 1))
		ghost_mat.set_shader_parameter("ghost_k", GHOST_K)
		ghost_mmi = MultiMeshInstance3D.new()
		ghost_mmi.multimesh = mm
		ghost_mmi.material_override = ghost_mat
		ghost_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ghost_mmi)
	var pm := MultiMesh.new()
	pm.transform_format = MultiMesh.TRANSFORM_3D
	pm.mesh = card_quad()
	pm.instance_count = 0
	pm.custom_aabb = aabb
	pr_mat = ShaderMaterial.new()
	pr_mat.shader = PR_SHADER_CPU if grid else PR_SHADER
	BoardView.apply(pr_mat)
	pr_mat.set_shader_parameter("ppm", ppm)
	pr_mat.set_shader_parameter("px_per_unit", ppm / 1024.0)
	_ball_scale()
	card_mats.append(pr_mat)
	tick_mats.append(pr_mat)
	pr_mmi = MultiMeshInstance3D.new()
	pr_mmi.multimesh = pm
	pr_mmi.material_override = pr_mat
	pr_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pr_mmi)
	sl.v3d_pr_mm = pm
	sl._pr_t0_seen = PackedInt32Array()   # (upload the missiles again into the new MultiMesh)
	_build_figures(sl)
	sl.upload()


## The men of the unit types the figure pack holds as 3D models (game/figures3d.gd; `--soldiers=model`, where the vertex stage reads a texture).
func _build_figures(sl) -> void:
	if figures != null:
		figures.drop()
		figures = null
		sl.figs = null
	if not Figures3D.wanted():
		return
	var f := Figures3D.new()
	add_child(f)
	if f.setup(self, sl):
		figures = f
		sl.figs = f
		f.set_zoom(cam_size, get_viewport().get_visible_rect().size.y)
	else:
		f.queue_free()
	print("FIGURES3D %s men=%d" % ["on" if figures != null else "off", figures.men if figures != null else 0])


func _men_params(mat: ShaderMaterial, sl) -> void:
	BoardView.apply(mat)
	mat.set_shader_parameter("ppm", ppm)
	mat.set_shader_parameter("px_per_unit", ppm / 1024.0)
	mat.set_shader_parameter("pal_tex", SoldierLayer.palette_texture())
	mat.set_shader_parameter("atlas_shade", load(SoldierLayer.ATLAS_SHADE_PATH) as Texture2D)
	mat.set_shader_parameter("atlas_mask", load(SoldierLayer.ATLAS_MASK_PATH) as Texture2D)
	mat.set_shader_parameter("proc_tex", sl._atlas)
	mat.set_shader_parameter("anim_on", 1.0 if sl.animate else 0.0)
	if SpriteOb.source != "":
		SpriteOb.apply_sheets(mat)
		mat.set_shader_parameter("ob_tab", SpriteOb.tab)
		mat.set_shader_parameter("ob_cell", SpriteOb.cells)
		mat.set_shader_parameter("ob_cell2", SpriteOb.cells2)
		mat.set_shader_parameter("ob_maxf", float(SpriteOb.max_frames))
		mat.set_shader_parameter("sheet_ppm", SpriteOb.ppm)
	else:
		var none := PackedVector4Array()
		none.resize(64)
		mat.set_shader_parameter("ob_cell", none)
		none.resize(16)
		mat.set_shader_parameter("ob_cell2", none)
	card_mats.append(mat)
	tick_mats.append(mat)


# --------------------------------------------------------------------------------------------- the kit

func _build_kits() -> void:
	var list: Array = []
	if battle.city != null and battle.city.kit != null:
		list.append(battle.city.kit)
	var tl = battle.terrain
	if tl != null and tl._land != null and tl._land.get("kit") != null:
		list.append(tl._land.kit)
	for k in list:
		if k.ob_mm == null or k.ob_mat == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = card_quad()
		mm.instance_count = k.ob_mm.instance_count
		mm.custom_aabb = AABB(Vector3(-60.0, ground_lo - 20.0, -60.0), Vector3(field_m.x + 120.0, ground_hi - ground_lo + 120.0, field_m.y + 120.0))
		var mat := ShaderMaterial.new()
		mat.shader = KIT_SHADER if BoardView.fine else KIT_SHADER_CPU
		copy_params(k.ob_mat, mat)
		BoardView.apply(mat)
		mat.set_shader_parameter("ppm", ppm)
		mat.set_shader_parameter("kit_ppm", KitOb.ppm)
		card_mats.append(mat)
		var ld0 = mat.get_shader_parameter("light_dir")
		_kit_ld.append([mat, ld0 if ld0 is Vector3 else PAINT_KEY])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)
		kits.append([k, mi, -1, -99])
		if Kit3D.ok():
			_build_meshes(k, mat)
	_solid_mat = ShaderMaterial.new()
	_solid_mat.shader = SOLID_SHADER
	gear_mi = MeshInstance3D.new()
	gear_mi.material_override = _solid_mat
	add_child(gear_mi)
	ship_mi = MeshInstance3D.new()
	ship_mi.material_override = _solid_mat
	add_child(ship_mi)
	var sg := Siege3D.new()
	add_child(sg)
	if sg.setup(self):
		siege = sg
	else:
		sg.queue_free()
	_build_fort()
	_build_walls()
	_build_heaps()
	refresh_kit(true)


## The fallen stake palisade stretches' stumps and heaps (game/stake_heap3d.gd): when the layout has a stake palisade at all.
func _build_heaps() -> void:
	for bd in sim.map_info.get("city", {}).get("buildings", []):
		if int(bd[4]) == MapGen.B_STAKES:
			var hp := StakeHeap3D.new()
			add_child(hp)
			hp.setup(self, Quality.is_low())
			heaps = hp
			return


## A West fort's three models (game/fort3d.gd; the town's models, game/town3d.gdshader, the kit's palette and light).
func _build_fort() -> void:
	if kits.is_empty() or not Fort3D.enabled():
		return
	var mat := ShaderMaterial.new()
	mat.shader = Town3D.SHADER
	copy_params(((kits[0][1] as MultiMeshInstance3D).material_override as ShaderMaterial), mat)
	mat.set_shader_parameter("kit_tex", Town3D.tex)
	var ft := Fort3D.new()
	add_child(ft)
	if ft.setup(self, mat):
		fort = ft
		mesh_mats.append(mat)
	else:
		ft.queue_free()


## The rings' wall towers and gate fronts (game/walls3d.gd; the town's models, material and light as the fort's).
func _build_walls() -> void:
	if kits.is_empty() or not Town3D.walls_on():
		return
	var mat := ShaderMaterial.new()
	mat.shader = Town3D.SHADER
	copy_params(((kits[0][1] as MultiMeshInstance3D).material_override as ShaderMaterial), mat)
	mat.set_shader_parameter("kit_tex", Town3D.tex)
	var w := Walls3D.new()
	add_child(w)
	if w.setup(self, mat):
		walls = w
		mesh_mats.append(mat)
	else:
		w.queue_free()


## The kit's rows again when they changed (a gate's state, a fallen house, a breach) or when the camera's yaw crossed into another
## quarter (the sheet pieces' renders); the siege gear each tick it may have moved; the ships when their state changed.
func refresh_kit(force := false) -> void:
	var sector := int(floor((rad_to_deg(BoardView.yaw) + 45.0) / 90.0))
	for e in kits:
		var k = e[0]
		if force or int(e[2]) != int(k.ob_rev) or int(e[3]) != sector or (e[1] as MultiMeshInstance3D).multimesh.instance_count != k.ob_mm.instance_count:
			e[2] = k.ob_rev
			e[3] = sector
			var mm: MultiMesh = (e[1] as MultiMeshInstance3D).multimesh
			mm.instance_count = k.ob_mm.instance_count
			var buf: PackedFloat32Array = k.ob_buffer_3d(float(sector) * 90.0)
			_hide_cards(k, buf)
			if buf.size() == mm.instance_count * 12 and buf.size() > 0:
				mm.buffer = buf
	for km in kit_meshes:
		if force or int(km["rev"]) != int((km["kit"]).ob_rev):
			_fill_meshes(km)
	if fort != null:
		fort.update(force)
	if walls != null:
		walls.update(force)
	if heaps != null:
		heaps.update(force)
	if siege != null:
		siege.update(force)   # (the models: the boxes' mesh stays empty)
		if gear_mi.mesh != null:
			gear_mi.mesh = null
	elif sim.n_eq > 0 and (force or sim.tick != _gear_tick) and battle.overlay != null:
		_gear_tick = sim.tick
		# (rebuilt only when a piece moved, turned or changed state: a native hash of the sim's gear arrays)
		var gsig := hash([sim.q_x, sim.q_y, sim.q_state, sim.q_face, sim.q_unit, sim.u_face, sim.u_alive])
		if force or gsig != _gear_sig:
			_gear_sig = gsig
			gear_mi.mesh = battle.overlay.gear_mesh()
	if battle.ships != null and battle.ships.has_method("sig") and (force or battle.ships.sig() != _ship_sig):
		_ship_sig = battle.ships.sig()
		ship_mi.mesh = battle.ships.build_mesh3d()


# --------------------------------------------------------------------------------------------- the kit's meshes (step two)

## The kit's card pieces that have a mesh (game/kit3d.gd) as meshes: a MultiMeshInstance3D per piece kind (TRANSFORM_3D, the
## culture in the custom data), one material for the kit (its palette and look copied from the oblique rows' material).
func _build_meshes(k, kmat: ShaderMaterial) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = KIT_MESH_SHADER
	copy_params(kmat, mat)
	mat.set_shader_parameter("kit_tex", Kit3D.tex)
	var inst := PackedInt32Array()
	var lms: Array = []
	for i in k.i_piece.size():
		var nm: String = KitAtlas.NAMES[k.i_piece[i]]
		if i < k._ob_slot.size() and k._ob_slot[i] >= 0 and Kit3D.has(nm):
			inst.append(i)
	for lm in k._ob_lm:
		if (lm as Array).size() >= 6 and (Kit3D.has(str(lm[1])) or Town3D.key_for_culture(Town3D.cult_prefix(k.lay, k.culture), str(lm[1])) != ""):
			lms.append(lm)
	if inst.is_empty() and lms.is_empty():
		return
	var km := {"kit": k, "mat": mat, "mmis": {}, "rev": -1, "inst": inst, "lm": lms, "tmat": null, "town": false, "pfx": "", "cult": false}
	mesh_mats.append(mat)
	if Town3D.ok() and not (k.lay.is_empty()) and int(k.lay.get("west", 0)) != 0:
		# (a West town's pieces with a model of the new set: game/town3d.gd; the Rome pack's and the native towns' keep the kit's)
		var tm := ShaderMaterial.new()
		tm.shader = Town3D.SHADER
		copy_params(kmat, tm)
		tm.set_shader_parameter("kit_tex", Town3D.tex)
		km["tmat"] = tm
		km["town"] = true
		km["pfx"] = Town3D.nation_prefix(k.lay)   # (the nation that built the town: its model set, game/town3d.gd)
		mesh_mats.append(tm)
	elif Town3D.ok() and not Town3D.culture_off() and not (k.lay.is_empty()):
		# (the Rome pack's towns and the West's native ones: the pieces the pack has a set for, game/town3d.gd cult_prefix)
		var cm := ShaderMaterial.new()
		cm.shader = Town3D.SHADER
		copy_params(kmat, cm)
		cm.set_shader_parameter("kit_tex", Town3D.tex)
		km["tmat"] = cm
		km["cult"] = true
		mesh_mats.append(cm)
	if km["tmat"] == null and Town3D.rocks_on():
		# (the outcrops' boulder models: a field has no town material, build the one the same way)
		for i in inst:
			if str(KitAtlas.NAMES[k.i_piece[i]]).begins_with("rock_"):
				var rm := ShaderMaterial.new()
				rm.shader = Town3D.SHADER
				copy_params(kmat, rm)
				rm.set_shader_parameter("kit_tex", Town3D.tex)
				km["tmat"] = rm
				mesh_mats.append(rm)
				break
	kit_meshes.append(km)


## The pieces' rows in the MultiMeshes again (built once, then when the kit's rows change: a fallen house is left out).
func _fill_meshes(km: Dictionary) -> void:
	var k = km["kit"]
	km["rev"] = k.ob_rev
	var rows := {}    # piece -> PackedFloat32Array (16 floats an instance)
	if not kit_meshes.is_empty() and km == kit_meshes[0]:
		town_fit_log.clear()
	for i in km["inst"]:
		if k.fallen(i) or k.wm_inst.has(i):
			continue   # (a tower drawn as a wall model, game/walls3d.gd, is not drawn here)
		var nm: String = KitAtlas.NAMES[k.i_piece[i]]
		var e: Vector2 = k.i_e[i]
		if km["tmat"] != null and ROCK_KEYS.has(nm) and Town3D.rocks_on():
			_rock_row(rows, k, i, nm, e)
			continue
		if km["town"] and Town3D.has(nm):
			if nm == "well" and Dress3D.well_replaced(k, i, sim):
				continue   # (the dressing draws the plaza's piece there)
			_town_row(rows, k, i, nm, e, str(km["pfx"]))
			continue
		if km["cult"]:
			var ck := Town3D.key_for_culture(Town3D.cult_prefix(k.lay, int(k.i_cul[i])), nm)
			if ck != "":
				if nm in DOOR_PIECES and _street_flip(k, i):
					e = -e
				_town_row(rows, k, i, nm, e, "", ck)
				continue
		if nm in DOOR_PIECES and _street_flip(k, i):
			e = -e
		var c := Kit3D.centre(nm)
		var sx: float = k.i_sx[i]
		var sy: float = k.i_sy[i]
		# (the footprint's centre on the instance's place, as the oblique sheet anchors the card)
		var o: Vector2 = k.i_pos[i] - e * (c.x * sx) - Vector2(e.y, -e.x) * (c.y * sy)
		_mesh_row(rows, nm, o, e, sx, sy, sy, float(k.i_cul[i]), _deck_fit(nm, k))
	for lm in km["lm"]:
		var yaw: float = lm[4]
		var sc: float = lm[5]
		var ln := str(lm[1])
		var le := Vector2(cos(yaw), sin(yaw))
		if km["town"] and Town3D.has(ln):
			_town_lm_row(rows, ln, lm[3], le, sc, float(k.culture), str(km["pfx"]))
			continue
		if km["cult"]:
			var lk := Town3D.key_for_culture(Town3D.cult_prefix(k.lay, k.culture), ln)
			if lk != "":
				_town_lm_row(rows, ln, lm[3], le, sc, float(k.culture), "", lk)
				continue
		_mesh_row(rows, ln, lm[3], le, sc, sc, sc, float(k.culture))
	var mmis: Dictionary = km["mmis"]
	if not km.has("tiers"):
		# (the town's pieces in tiers by the zoom: _town_tiers_node; the old kit's meshes stay one MultiMesh a kind)
		var tn: Array = []
		for t in 2:
			var nd := Node3D.new()
			nd.name = ["town_far", "town_near"][t]
			nd.visible = false
			add_child(nd)
			tn.append(nd)
		km["tiers"] = tn
		km["near"] = {}
	for nm in rows:
		var buf: PackedFloat32Array = rows[nm]
		var mi: MultiMeshInstance3D = mmis.get(nm)
		var town: bool = nm.begins_with(TOWN_KEY)
		if mi == null:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = Town3D.mesh_lod(nm.substr(TOWN_KEY.length()), 2) if town else Kit3D.mesh(nm)
			mm.custom_aabb = AABB(Vector3(-60.0, ground_lo - 20.0, -60.0), Vector3(field_m.x + 120.0, ground_hi - ground_lo + 140.0, field_m.y + 120.0))
			mi = MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = km["tmat"] if town else km["mat"]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mi.name = ("town3d_" + nm.substr(TOWN_KEY.length())) if town else ("kit3d_" + nm)
			if town:
				(km["tiers"][0] as Node3D).add_child(mi)
			else:
				add_child(mi)
			mmis[nm] = mi
		mi.multimesh.instance_count = buf.size() / 16
		mi.multimesh.buffer = buf
		if town:
			_town_far_caster(km, nm, mi, buf)
			_town_chunks(km, nm, buf)
	for nm in mmis:
		if not rows.has(nm):
			(mmis[nm] as MultiMeshInstance3D).multimesh.instance_count = 0
			if str(nm).begins_with(TOWN_KEY):
				_town_far_caster(km, nm, mmis[nm], PackedFloat32Array())
				_town_chunks(km, nm, PackedFloat32Array())
	mesh_instances = 0
	for e2 in kit_meshes:
		for nm2 in e2["mmis"]:
			mesh_instances += (e2["mmis"][nm2] as MultiMeshInstance3D).multimesh.instance_count
	_town_count()
	town_tier = -1
	set_town_zoom(cam_size)


# --------------------------------------------------------------------------------------------- the town's tiers (2026-11-25)

## The town's pieces by the zoom (docs/design/art_pipeline.md "The scene's load (as built, 2026-11-25)"): the far tier is one
## MultiMesh a piece kind over the whole map in its FAR form (Town3D.mesh_lod 2: the small dressing left out), casting its own shadow;
## the near tiers are the same rows cut into TOWN_CHUNK_M squares of ground (each its own MultiMesh with a tight box, so what is off
## the screen and out of the lamp's reach is culled) with a shadow-only twin: MID draws the LITE form and casts the FAR one, NEAR draws
## the full form and casts the LITE one. One tier shows at a time, with TOWN_HYST either side of a threshold (cam_size, metres of ground across the screen's height).
const TOWN_CHUNK_M := 64.0
const TOWN_T_NEAR := 45.0        # cam_size at or below: NEAR (the full forms)
const TOWN_T_FAR := 75.0         # cam_size above: FAR; between: MID
const TOWN_HYST := 0.08
const TOWN_BOX_TOP := 60.0
var town_tier := -1              # 0 far, 1 mid, 2 near; -1 none yet
var town_tris_far := 0           # triangles one pass draws of the far tier (the whole map)
var town_tris_full := 0          # ... of the full forms, every chunk


## The far tier's shadow: a shadow-only twin of the kind's MultiMesh in the BODY form (Town3D.mesh_lod 3), the drawn one casting none.
func _town_far_caster(km: Dictionary, nm: String, mi: MultiMeshInstance3D, buf: PackedFloat32Array) -> void:
	if not km.has("far_sh"):
		km["far_sh"] = {}
	var tw: MultiMeshInstance3D = km["far_sh"].get(nm)
	if tw == null:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = Town3D.mesh_lod(nm.substr(TOWN_KEY.length()), 3)
		mm.custom_aabb = mi.multimesh.custom_aabb
		tw = MultiMeshInstance3D.new()
		tw.multimesh = mm
		tw.material_override = mi.material_override
		tw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		tw.name = str(mi.name) + "_sh"
		(km["tiers"][0] as Node3D).add_child(tw)
		km["far_sh"][nm] = tw
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tw.multimesh.instance_count = buf.size() / 16
	if buf.size() > 0:
		tw.multimesh.buffer = buf


## One piece kind's chunks again from its rows (an empty buffer clears them).
func _town_chunks(km: Dictionary, nm: String, buf: PackedFloat32Array) -> void:
	var near: Dictionary = km["near"]
	var piece := nm.substr(TOWN_KEY.length())
	var n := buf.size() / 16
	var ncx := maxi(int(ceilf(field_m.x / TOWN_CHUNK_M)) + 1, 1)
	var ncz := maxi(int(ceilf(field_m.y / TOWN_CHUNK_M)) + 1, 1)
	var by := {}   # chunk -> PackedFloat32Array
	for i in n:
		var o := i * 16
		var c := clampi(int(buf[o + 11] / TOWN_CHUNK_M), 0, ncz - 1) * ncx + clampi(int(buf[o + 3] / TOWN_CHUNK_M), 0, ncx - 1)
		var cb: PackedFloat32Array = by.get(c, PackedFloat32Array())
		cb.append_array(buf.slice(o, o + 16))
		by[c] = cb
	var bx := Town3D.box(piece)
	var reach := maxf(bx.position.length(), bx.end.length())
	for key in near:
		var e: Array = near[key]
		if str(e[0]) == nm and not by.has(int(e[1])):
			(e[2] as MultiMeshInstance3D).multimesh.instance_count = 0
			(e[3] as MultiMeshInstance3D).multimesh.instance_count = 0
	for c in by:
		var cb: PackedFloat32Array = by[c]
		var lo := Vector3(1e9, 1e9, 1e9)
		var hi := Vector3(-1e9, -1e9, -1e9)
		for i in cb.size() / 16:
			var o := i * 16
			var s := maxf(maxf(Vector3(cb[o], cb[o + 4], cb[o + 8]).length(), Vector3(cb[o + 1], cb[o + 5], cb[o + 9]).length()),
				Vector3(cb[o + 2], cb[o + 6], cb[o + 10]).length())
			var r := reach * s + 1.0
			var p := Vector3(cb[o + 3], cb[o + 7], cb[o + 11])
			lo = lo.min(p - Vector3(r, r + 2.0, r))
			hi = hi.max(p + Vector3(r, r + 2.0 + maxf(cb[o + 14], 0.0), r))
		var box := AABB(lo, hi - lo)
		# (Measured, 2026-11-25: a caster's box that ends under about TOWN_BOX_TOP over the board's highest ground loses its shadow in
		# the lamp's map, though it holds every vertex; the shadow twin's box is raised to it, the drawn one stays tight.)
		var sh_box := AABB(lo, Vector3(hi.x, maxf(hi.y, ground_hi + TOWN_BOX_TOP), hi.z) - lo)
		var key := "%s#%d" % [nm, c]
		var e: Array = near.get(key, [])
		if e.is_empty():
			var pair: Array = []
			for sh in 2:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_custom_data = true
				mm.mesh = Town3D.mesh_lod(piece, 1) if sh == 1 else Town3D.mesh(piece)
				var mi := MultiMeshInstance3D.new()
				mi.multimesh = mm
				mi.material_override = km["tmat"]
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if sh == 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.name = "town3d_%s_%d%s" % [piece, c, "_sh" if sh == 1 else ""]
				(km["tiers"][1] as Node3D).add_child(mi)
				pair.append(mi)
			e = [nm, c, pair[0], pair[1]]
			near[key] = e
		for j in [2, 3]:
			var mm2: MultiMesh = (e[j] as MultiMeshInstance3D).multimesh
			mm2.custom_aabb = box if j == 2 else sh_box
			mm2.instance_count = cb.size() / 16
			mm2.buffer = cb


## The triangles of the town's tiers (one pass): the far forms over the whole map, the full forms in every chunk.
func _town_count() -> void:
	town_tris_far = 0
	town_tris_full = 0
	for km in kit_meshes:
		for nm in km["mmis"]:
			if str(nm).begins_with(TOWN_KEY):
				var n: int = (km["mmis"][nm] as MultiMeshInstance3D).multimesh.instance_count
				var piece := str(nm).substr(TOWN_KEY.length())
				town_tris_far += n * Town3D.lod_tris(piece, 2)
				town_tris_full += n * Town3D.tris(piece)


## The scene's share of a frame for the telemetry (game/battle.gd's perf row), counted cheaply: the triangles one pass of the town and
## of the trees draws in the ground in view (the shadow pass draws about as many again), the tiers in force (town 0 far, 1 mid, 2 near;
## trees the same, -1 untiered; ground 1 its far form) and the lamp's splits.
func scene_counts() -> Dictionary:
	return {"town_tris": town_tris(view_rect), "tree_tris": plants.visible_tris(view_rect) if plants != null else 0,
		"town_lod": town_tier, "tree_lod": int(plants.tier) if plants != null else -1,
		"ground_lod": 1 if ground_far != null and (ground_far.visible or ground_whole.visible) else 0,
		"splits": 1 if lamp != null and lamp.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL else 2}


## The town's tier for the zoom (sync_camera); a no-op while it holds. MID and NEAR share the chunks: the visible one swaps its mesh.
func set_town_zoom(cs: float) -> void:
	var t := town_tier
	if t < 0:
		t = 0 if cs > TOWN_T_FAR else (1 if cs > TOWN_T_NEAR else 2)
	else:
		if t == 0 and cs < TOWN_T_FAR * (1.0 - TOWN_HYST):
			t = 1
		elif t == 2 and cs > TOWN_T_NEAR * (1.0 + TOWN_HYST):
			t = 1
		if t == 1:
			if cs > TOWN_T_FAR * (1.0 + TOWN_HYST):
				t = 0
			elif cs < TOWN_T_NEAR * (1.0 - TOWN_HYST):
				t = 2
	if t == town_tier:
		return
	town_tier = t
	for km in kit_meshes:
		if not km.has("tiers"):
			continue
		(km["tiers"][0] as Node3D).visible = t == 0
		(km["tiers"][1] as Node3D).visible = t > 0
		for key in km["near"]:
			var e: Array = km["near"][key]
			var piece := str(e[0]).substr(TOWN_KEY.length())
			(e[2] as MultiMeshInstance3D).multimesh.mesh = Town3D.mesh(piece) if t == 2 else Town3D.mesh_lod(piece, 1)
			(e[3] as MultiMeshInstance3D).multimesh.mesh = Town3D.mesh_lod(piece, 1 if t == 2 else 2)


## The town's triangles one pass draws in the tier showing (the telemetry's town_tris: the far tier whole, a near tier's chunks that
## meet the ground the camera sees, `r` in metres).
func town_tris(r := Rect2()) -> int:
	if town_tier <= 0:
		return town_tris_far
	var n := 0
	for km in kit_meshes:
		if not km.has("near"):
			continue
		for key in km["near"]:
			var e: Array = km["near"][key]
			var mm: MultiMesh = (e[2] as MultiMeshInstance3D).multimesh
			if mm.instance_count == 0:
				continue
			if r.has_area():
				var bb := mm.custom_aabb
				if not r.intersects(Rect2(bb.position.x, bb.position.z, bb.size.x, bb.size.z)):
					continue
			n += mm.instance_count * Town3D.lod_tris(str(e[0]).substr(TOWN_KEY.length()), 0 if town_tier == 2 else 1)
	return n


const TOWN_KEY := "town:"   # (a row / MultiMesh key of a piece drawn as the new model)
## Pieces laid end to end along a line (their length fits the run, not a lot): the new model is stretched along its length.
const TOWN_TILED := ["lowwall", "pier", "stakes"]
## Buildings that always take the town's own palette.
const TOWN_OWN_PAL := ["church", "governor", "magazine", "warehouse"]
const TOWN_PALS := [4, 6, 7]
const TOWN_FIT_LO := 0.85
const TOWN_FIT_HI := 1.2
var town_fit_log: Array = []   # [piece, scale, clamped] of the last fill (a test's and the report's read)


## The palette of building `i`: the town's own (the instance's culture) 60 %, each of the other two 20 %, by a stable hash of its
## lot's place (never of the frame or the yaw); props and the civic pieces keep the town's.
static func town_palette(nm: String, base: int, is_bld: bool, pos: Vector2) -> int:
	if not is_bld or nm in TOWN_OWN_PAL or not base in TOWN_PALS:
		return base
	var h := absi(int(roundf(pos.x * 10.0)) * 73856093 ^ int(roundf(pos.y * 10.0)) * 19349663) % 100
	if h < 60:
		return base
	var others: Array = []
	for c in TOWN_PALS:
		if c != base:
			others.append(c)
	return others[0] if h < 80 else others[1]


## The model of building `nm` at a lot: one of Town3D.variants(nm) by a stable hash of the lot's place (another hash than the palette's).
static func town_variant(nm: String, is_bld: bool, pos: Vector2, pfx := "", base := "") -> String:
	var key := base if base != "" else Town3D.key_for(pfx, nm)   # (the nation's piece when it has one: its variants, not the Spanish piece's)
	if not is_bld:
		return key
	var vs := Town3D.variants(key)
	if vs.size() < 2:
		return key
	var h := absi((int(roundf(pos.x * 10.0)) * 668265263 + 374761393) ^ (int(roundf(pos.y * 10.0)) * 2246822519 + 3266489917)) / 7
	return vs[h % vs.size()]


## One instance of a new model: the old mesh's footprint (its bounds times the old scale) on the old place, the new model fitted
## into it uniformly in x and z (0.85 .. 1.2), height 1.0 (the decks are the sim's), turned as the old mesh was.
func _town_row(rows: Dictionary, k, i: int, nm: String, e: Vector2, pfx := "", base := "") -> void:
	var old := Kit3D.mesh(nm).get_aabb() if Kit3D.has(nm) else AABB()
	var is_bld := int(k.i_bld[i]) >= 0
	var vn := town_variant(nm, is_bld, k.i_pos[i], pfx, base)
	var nb := Town3D.box(vn)
	var sx: float = k.i_sx[i]
	var sy: float = k.i_sy[i]
	var f := Vector2(-e.y, e.x)
	var rx := 1.0
	var rz := 1.0
	if old.size.x > 0.1 and old.size.z > 0.1 and nb.size.x > 0.1 and nb.size.z > 0.1:
		rx = old.size.x * sx / nb.size.x
		rz = old.size.z * sy / nb.size.z
	var s := clampf(minf(rx, rz), TOWN_FIT_LO, TOWN_FIT_HI)
	var scx := s
	if nm in TOWN_TILED:
		scx = clampf(rx, 0.5, 2.0)
	town_fit_log.append([vn, s, s != minf(rx, rz)])
	var c := nb.position + nb.size * 0.5
	var o: Vector2 = k.i_pos[i] - e * (c.x * scx) - f * (c.z * s)
	if is_bld and BattleKit.DECK_DM.has(nm):
		# (the men on a held roof stand at the sim's deck: the new model's deck is that height at y scale 1.0, where the old mesh's
		# deck scaled with its lot's depth and held_dm followed it)
		BattleKit.held_dm[int(k.i_bld[i])] = int(BattleKit.DECK_DM[nm])
	var pal := town_palette(nm, int(k.i_cul[i]), is_bld, k.i_pos[i])
	_mesh_row(rows, TOWN_KEY + vn, o, e, scx, s, 1.0, float(pal))


const ROCK_KEYS := {"rock_a": "rk_a", "rock_b": "rk_b", "rock_c": "rk_c"}
const ROCK_FIT_LO := 0.4
const ROCK_FIT_HI := 2.5


## One outcrop boulder as its model: one scale in x and z that fits the model's larger horizontal side to the larger side the old piece
## covered (its bounds times its scale; 0.4 .. 2.5), the height the kit's height scale (the sim's outcrop height / 2.2, 0.5 .. 1.6) gives it on top of that scale, the
## model's footprint middle on the instance's place, turned as the old piece was.
func _rock_row(rows: Dictionary, k, i: int, nm: String, e: Vector2) -> void:
	var key: String = ROCK_KEYS[nm]
	var old := Kit3D.mesh(nm).get_aabb()
	var nb := Town3D.box(key)
	var sx: float = k.i_sx[i]
	var sy: float = k.i_sy[i]
	var hs: float = k.i_hs[i]
	var oside := maxf(old.size.x * sx, old.size.z * sy)
	var nside := maxf(nb.size.x, nb.size.z)
	var raw := oside / maxf(nside, 0.01)
	var s := clampf(raw, ROCK_FIT_LO, ROCK_FIT_HI)
	var sh := hs * s   # (the model at its fitted scale, stretched by the kit's height scale: a 4 m outcrop stands about 4 m, where old.end.y / nb.end.y would have made it 6)
	var f := Vector2(-e.y, e.x)
	var c := nb.position + nb.size * 0.5
	var o: Vector2 = k.i_pos[i] - e * (c.x * s) - f * (c.z * s)
	_mesh_row(rows, TOWN_KEY + key, o, e, s, s, sh, float(k.i_cul[i]))


## A civic or landmark piece with a new model (the plaza's church, the great house): fitted into the footprint the old mesh covered
## (its bounds times its scale), one scale for all three axes (0.85 .. 1.35: it stands no men, so its height may follow), its
## middle on the old footprint's middle, turned as the old mesh was.
func _town_lm_row(rows: Dictionary, nm: String, o: Vector2, e: Vector2, sc: float, cul: float, pfx := "", base := "") -> void:
	var old := Kit3D.mesh(nm).get_aabb() if Kit3D.has(nm) else AABB()
	if old.size.x <= 0.1 and KitAtlas2.NAMES.has(nm):
		# (a landmark with no old mesh: the card's footprint, piece frame, the front at -z)
		var ft: Array = KitAtlas2.FOOT[KitAtlas2.NAMES.find(nm)]
		old = AABB(Vector3(float(ft[0]), 0.0, float(ft[1])), Vector3(float(ft[2]) - float(ft[0]), float(ft[4]), float(ft[3]) - float(ft[1])))
	var key := base if base != "" else Town3D.key_for(pfx, nm)
	var nb := Town3D.box(key)
	var f := Vector2(-e.y, e.x)
	var s := sc
	if old.size.x > 0.1 and old.size.z > 0.1 and nb.size.x > 0.1 and nb.size.z > 0.1:
		s = clampf(minf(old.size.x * sc / nb.size.x, old.size.z * sc / nb.size.z), 0.85, 1.35)
	var oc := old.position + old.size * 0.5
	var c := nb.position + nb.size * 0.5
	var at := o + e * (oc.x * sc - c.x * s) + f * (oc.z * sc - c.z * s)
	town_fit_log.append([key, s, false])
	_mesh_row(rows, TOWN_KEY + key, at, e, s, s, s, cul)


## One instance: the piece's origin `o` (m, the map), its right `e` (a unit vector on the map, y down), scales along its right,
## its depth (toward its outer side) and up; standing on the board's ground under the origin.
func _mesh_row(rows: Dictionary, nm: String, o: Vector2, e: Vector2, sx: float, sy: float, sz: float, cul: float,
		fit := Vector3.ZERO) -> void:
	var g := BoardView.ground_m(o * ppm)
	var bx := Vector3(e.x * sx, 0.0, e.y * sx)
	var by := Vector3(0.0, sz, 0.0)
	var bz := Vector3(-e.y * sy, 0.0, e.x * sy)
	var buf: PackedFloat32Array = rows.get(nm, PackedFloat32Array())
	buf.append_array(PackedFloat32Array([bx.x, by.x, bz.x, o.x, bx.y, by.y, bz.y, g, bx.z, by.z, bz.z, o.y, cul, fit.x, fit.y, fit.z]))
	rows[nm] = buf


## The pieces whose deck the men stand on at the sim's walk height: piece -> [the deck's height in the mesh (m), the scale of what
## stands above it (a timber tower's log ring is a low stake line, not 4.4 m)]. tools/battlekit/build.py b_tower_round (the
## platform at 10.0), b_tower_timber (2.8), the bastion (5.0, kit3d.res's top faces; tests/zz probe 2026-11-07).
const DECK_FIT := {"tower_round": [10.0, 1.0], "tower_timber": [2.8, 0.3], "bastion": [5.0, 1.0]}


## The instance's custom data for the deck fit (kit_mesh3d.gdshader): (deck in the mesh, the walk's height m, the scale above),
## or zero for a piece that keeps its own shape (no walls: a field's pieces, a sea fort with no wall height).
func _deck_fit(nm: String, k) -> Vector3:
	if not DECK_FIT.has(nm):
		return Vector3.ZERO
	var hm := float(int(k.lay.get("wall_h_m", 0)))
	if hm <= 0.0:
		return Vector3.ZERO
	var f: Array = DECK_FIT[nm]
	return Vector3(float(f[0]), hm, float(f[1]))


## Whether a Rome house's door (its outer side, +y in the kit's frame) should turn round: its own side faces a building, a wall
## or the water a few metres out and the other side the street (the sim's obstacle cells, read only).
func _street_flip(k, i: int) -> bool:
	if sim.obs_on == 0 or MapGen.west_kit(k.lay):
		return false
	var e: Vector2 = k.i_e[i]
	var f := Vector2(e.y, -e.x)
	var o: Vector2 = k.i_pos[i]
	var d := maxf(k.i_sy[i] * 4.0, 3.0) + 2.5
	var a := o + f * d
	var b := o - f * d
	var ka: int = sim.obs_kind(int(a.x * 1024.0), int(a.y * 1024.0))
	var kb: int = sim.obs_kind(int(b.x * 1024.0), int(b.y * 1024.0))
	return ka != MapGen.C_OPEN and ka != MapGen.C_RUBBLE and (kb == MapGen.C_OPEN or kb == MapGen.C_RUBBLE)


## The cards of the pieces drawn as meshes left out of the kit's rows (the row's code 0: no vertex lands on the board).
func _hide_cards(k, buf: PackedFloat32Array) -> void:
	for km in kit_meshes:
		if km["kit"] != k:
			continue
		for i in km["inst"]:
			var sl: int = k._ob_slot[i] if i < k._ob_slot.size() else -1
			if sl >= 0 and sl * 12 + 8 < buf.size():
				buf[sl * 12 + 8] = 0.0
		for lm in km["lm"]:
			var w: int = lm[0]
			var sl2: int = k._ob_wslot[w] if w < k._ob_wslot.size() else -1
			if sl2 >= 0 and sl2 * 12 + 8 < buf.size():
				buf[sl2 * 12 + 8] = 0.0


# --------------------------------------------------------------------------------------------- trees

## The woods and orchards as cards: the tree layer's instances (x, y, radius in world px, the kind code) at their ground height,
## drawn from the oblique kit sheet's tree sprites (its 40 degree renders face the camera at any yaw: a tree reads alike round).
func _build_trees() -> void:
	var tl = battle.trees
	if tl == null or tl.data3d.is_empty() or tl._kit_mat == null or not KitOb.ok():
		return
	var src: PackedFloat32Array = tl.data3d
	var n := src.size() / 16
	var buf := PackedFloat32Array()
	buf.resize(n * 16)
	for i in n:
		var o := i * 16
		var x := src[o + 12]
		var y := src[o + 13]
		var h := BoardView.ground_m(Vector2(x, y))
		buf[o] = 1.0
		buf[o + 3] = x / ppm
		buf[o + 5] = 1.0
		buf[o + 7] = h
		buf[o + 10] = 1.0
		buf[o + 11] = y / ppm
		buf[o + 12] = x
		buf[o + 13] = y
		buf[o + 14] = src[o + 14]
		buf[o + 15] = src[o + 15]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = card_quad()
	mm.instance_count = n
	mm.buffer = buf
	mm.custom_aabb = AABB(Vector3(-40.0, ground_lo - 10.0, -40.0), Vector3(field_m.x + 80.0, ground_hi - ground_lo + 60.0, field_m.y + 80.0))
	tree_mat = ShaderMaterial.new()
	tree_mat.shader = TREE_SHADER
	copy_params(tl._kit_mat, tree_mat)
	if "--v3d-debug" in OS.get_cmdline_user_args():
		print("TREES pidx ", tree_mat.get_shader_parameter("pidx"), " rects0 ", (tree_mat.get_shader_parameter("rects") as PackedVector4Array).slice(0, 4), " anch0 ", (tree_mat.get_shader_parameter("anch") as PackedVector4Array).slice(0, 4), " alb ", tree_mat.get_shader_parameter("albedo_tex"), " code0 ", buf.slice(12, 16))
	tree_mat.set_shader_parameter("ppm", ppm)
	var tld = tree_mat.get_shader_parameter("light_dir")
	_tree_ld = tld if tld is Vector3 else PAINT_KEY
	card_mats.append(tree_mat)
	tree_mmi = MultiMeshInstance3D.new()
	tree_mmi.multimesh = mm
	tree_mmi.material_override = tree_mat
	tree_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(tree_mmi)


## The plants as models (game/plants3d.gd): the trees, the cover, the undergrowth and the maize in place of the cards. The cards stay
## (hidden) so Graphics Low can bring them back.
func _build_plants() -> void:
	var pl := Plants3D.new()
	add_child(pl)
	var ground_mat := terrain_mat
	if pl.setup(self):
		plants = pl
		if tree_mmi != null:
			tree_mmi.visible = false
		mesh_mats.append(pl.mat)
		card_mats.append(pl.mat)
	else:
		pl.queue_free()
	if ground_mat != null:
		ground_mat.set_shader_parameter("crown_discs", 0.0 if plants != null else 1.0)


## A West town's back-yard plants (the kit is built by now).
func _build_plant_yards() -> void:
	if plants != null and not kits.is_empty():
		plants.add_yards((kits[0][0]))


## A card: a quad whose corners (its UV, 0..1, v up) the card shaders place in the camera's plane.
static func card_quad() -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0), Vector3(-1, 1, 0)])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.custom_aabb = AABB(Vector3(-4, -4, -4), Vector3(8, 8, 8))
	return am


## Every uniform of dst's shader that src holds (the 2D layer's built textures and looks).
static func copy_params(src: ShaderMaterial, dst: ShaderMaterial) -> void:
	for u in dst.shader.get_shader_uniform_list():
		var nm := str(u["name"])
		var v = src.get_shader_parameter(nm)
		if v != null:
			dst.set_shader_parameter(nm, v)


## The muzzle flashes and the gun smoke as billboards with depth, the flash's pooled light (game/fx3d.gd).
func _build_fx() -> void:
	fx = Fx3D.new()
	add_child(fx)
	fx.setup(self)


## The fortified camp's 3D dressing when the battle has one (game/camp3d.gd; none without the models).
func _build_camp() -> void:
	if "--no-camp3d" in OS.get_cmdline_user_args():
		return
	var c := Camp3D.new()
	add_child(c)
	if c.setup(self, _camp_theme_arg()):
		camp = c
	else:
		c.queue_free()


## A river crossing's bridge (game/bridge3d.gd; none on a ford or a map without a river).
func _build_bridge() -> void:
	if not Bridge3D.has_bridge(sim):
		return
	var b := Bridge3D.new()
	add_child(b)
	if b.setup(self):
		bridge = b
	else:
		b.queue_free()


static func _camp_theme_arg() -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--camp-theme="):
			return str(a).get_slice("=", 1)
	return ""


# --------------------------------------------------------------------------------------------- the camera

## Place the Camera3D (and the lamp, the shadow range, the cards' camera terms) from the battle's Camera2D: its canvas transform
## gives the board point at the screen's centre and the zoom; BoardView gives the yaw and the elevation.
## The missiles' material learns how many metres of the camera's plane one logical screen pixel is (cam_size over the viewport's visible
## height in logical pixels: what the player sees, whatever the 3D's render scale), so the musket ball's card can be capped in width.
func _ball_scale() -> void:
	if pr_mat == null:
		return
	var h := maxf(get_viewport().get_visible_rect().size.y, 1.0)
	pr_mat.set_shader_parameter("m_per_px", cam_size / h)


func sync_camera() -> void:
	if battle == null or battle.camera == null:
		return
	var c2: Camera2D = battle.camera
	c2.force_update_scroll()
	var ct := get_viewport().canvas_transform
	var vp := get_viewport().get_visible_rect().size
	var z := ct.x.length()
	if z <= 0.0:
		return
	var bc := ct.affine_inverse() * (vp * 0.5)
	var w := BoardView.dir_r * bc.x + BoardView.dir_f * (bc.y / BoardView.ob_c)
	var t3 := Vector3(w.x / ppm, 0.0, w.y / ppm)
	var b := Basis(Vector3.UP, BoardView.yaw) * Basis(Vector3.RIGHT, -deg_to_rad(BoardView.elev_deg))
	cam_size = vp.y / (z * ppm)
	var span := maxf(cam_size * vp.x / maxf(vp.y, 1.0), cam_size)
	var dist := span + (ground_hi - ground_lo) + 60.0
	cam.transform = Transform3D(b, t3 + b.z * dist)
	cam.size = cam_size
	_ball_scale()
	var reach_g := maxf(span, cam_size / maxf(sin(deg_to_rad(BoardView.elev_deg)), 0.1)) * 0.5
	view_rect = Rect2(t3.x - reach_g, t3.z - reach_g, reach_g * 2.0, reach_g * 2.0)
	if plants != null:
		plants.set_zoom(cam_size)   # (the plants' tier follows the zoom; a no-op while it holds)
	set_town_zoom(cam_size)   # (the town's tier too)
	_ground_zoom(cam_size)
	if figures != null:
		figures.set_zoom(cam_size, vp.y)   # (the figures' tier too)
	# Near and far hug the ground the camera sees (the screen's half height along the ground's slope in the view, the relief and
	# the tallest pieces either way, the table under the slab): an orthographic camera's directional shadow covers its whole
	# near-far range (Godot ignores directional_shadow_max_distance there), so a loose far spread the shadow map over empty air.
	var e := deg_to_rad(BoardView.elev_deg)
	var hmax := maxf(absf(ground_lo), absf(ground_hi)) + SLAB_BELOW + 30.0
	var reach := cam_size * 0.5 * cos(e) / maxf(sin(e), 0.1) + hmax / maxf(sin(e), 0.1) + 10.0
	cam.near = maxf(1.0, dist - reach)
	cam.far = dist + reach
	lamp.directional_shadow_max_distance = cam.far
	if splits_auto:
		# (2026-11-25) Two splits draw every caster twice; past SPLITS_ONE_OVER one map covers the ground in view at more texels a metre
		# than the screen has pixels (a 4096 map over 200 m against 450 px), so the second split buys nothing there.
		var one := cam_size > SPLITS_ONE_OVER
		var mode := DirectionalLight3D.SHADOW_ORTHOGONAL if one else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		if lamp.directional_shadow_mode != mode:
			lamp.directional_shadow_mode = mode
	var kd := lamp.transform.basis.z   # (toward the lamp: it shines along its -z)
	# The lamp in the camera's frame: the painted key turned by the camera's yaw against the lamp's (0 at the opening yaw).
	var rel := lamp_yaw - BoardView.yaw if lamp_yaw > -999.0 else 0.0
	var sk := _turn2(Vector2(PAINT_KEY.x, PAINT_KEY.y), rel)
	var side := side_amt * (sk.x - PAINT_KEY.x) / Vector2(PAINT_KEY.x, PAINT_KEY.y).length() * 0.5
	var gk := GHOST_K * lerpf(1.0, GHOST_FAR_K, smoothstep(GHOST_NEAR_M, GHOST_FAR_M, cam_size))
	if ghost_mat != null:
		ghost_mat.set_shader_parameter("ghost_k", gk)
	if figures != null:
		figures.set_ghost_k(gk)   # (the figures' ghost: the same strength)
	if tree_mat != null:
		var t2 := _turn2(Vector2(_tree_ld.x, _tree_ld.y), rel)
		tree_mat.set_shader_parameter("light_dir", Vector3(t2.x, t2.y, _tree_ld.z))
	for m in mesh_mats:
		m.set_shader_parameter("key_dir", kd)
	for m in card_mats:
		m.set_shader_parameter("cam_r", b.x)
		m.set_shader_parameter("cam_u", b.y)
		m.set_shader_parameter("cam_b", b.z)
		m.set_shader_parameter("cam_yaw", BoardView.yaw)
		m.set_shader_parameter("side_k", side)


## Stand the lamp in the room at yaw y (the battle's opening yaw: called once, at the first camera sync after the battle set its
## view; tests may call it again): its light, the kit's wall faces' key and the Low board's painted hill shade follow it.
func set_lamp(y: float) -> void:
	lamp_yaw = y
	print("view3d: the lamp stands at yaw %.0f (from %.0f degrees, %.1f up)" % [rad_to_deg(y), fposmod(-38.7 - rad_to_deg(y), 360.0), 50.3])
	lamp.transform = Transform3D(Basis(Vector3.UP, y) * _lamp_basis(), Vector3.ZERO)
	for e in _kit_ld:
		var ld: Vector3 = e[1]
		var w := _turn2(Vector2(ld.x, ld.y), y)
		(e[0] as ShaderMaterial).set_shader_parameter("light_dir", Vector3(w.x, w.y, ld.z))
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("fake_ld", _turn2(Vector2(0.6154, 0.7882), y))


## A ground direction (x, y: the 2D world's or the screen's, y toward the viewer at yaw 0) turned as Basis(UP, a) turns (x, z).
static func _turn2(v: Vector2, a: float) -> Vector2:
	return Vector2(v.x * cos(a) + v.y * sin(a), -v.x * sin(a) + v.y * cos(a))


static func _lamp_basis() -> Basis:
	return Table3D.lamp_basis()


## The Paths overlay (game/city_layer.gd set_paths_alpha builds and fades it) drawn by the board's shader.
var _paths_tex: Texture2D = null


func _build_ground_canvas() -> void:
	var tl = battle.terrain
	var city_on: bool = sim.city_on != 0 and sim.map_info is Dictionary and sim.map_info.has("city")
	if not city_on or terrain_mat == null:
		return
	var fpx: Vector2 = BoardView.field_px
	var sc := minf(0.5, 4096.0 / maxf(fpx.x, fpx.y))
	_gc_vp = SubViewport.new()
	_gc_vp.size = Vector2i(maxi(int(fpx.x * sc), 1), maxi(int(fpx.y * sc), 1))
	_gc_vp.transparent_bg = true
	_gc_vp.disable_3d = true
	_gc_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_gc_node = _GroundDraw.new()
	_gc_node.sim = sim
	_gc_node.k = ppm
	_gc_node.plan = CityDraw.plan_surround(sim)
	var pal_i := int(sim.ter_info.get("palette", 0))
	_gc_node.base = GroundPalette.get_palette(pal_i)["base"]
	_gc_node.pal_i = pal_i
	_gc_node.low = Quality.is_low()
	_gc_node.board = BattleLook.is_diorama() and not ("--no-splat" in OS.get_cmdline_user_args())
	_gc_node.decals = tl != null and tl._decals != null
	_gc_node.g2 = Ground2.enabled() and tl != null and tl.field_cells > 0
	_gc_vp.add_child(_gc_node)
	add_child(_gc_vp)
	_gc_vp.canvas_transform = Transform2D.IDENTITY.scaled(Vector2(sc, sc))   # (once in the tree: its canvas exists)
	_gc_rub = sim.rub_n
	_gc_node.cells = CityDraw.rubble_cells(sim)
	terrain_mat.set_shader_parameter("gc_tex", _gc_vp.get_texture())
	terrain_mat.set_shader_parameter("gc_rect", Vector4(0.0, 0.0, fpx.x, fpx.y))


## now_ms: the wall-clock time in ms (default the clock; a test passes its own). The first change after a quiet time redraws at
## once; later changes are held until GC_HOLD_MS after the last redraw, then one redraw shows them all (the last change is never lost).
func _ground_canvas_refresh(now_ms: int = -1) -> void:
	if _gc_vp == null:
		return
	if now_ms < 0:
		now_ms = Time.get_ticks_msec()
	var rebind := false
	if _gc_node.sim != sim:
		_gc_node.sim = sim   # (a co-op battle rebinds to the session's sim after setup: the ground canvas follows it, redrawn once)
		_gc_rub = -1
		rebind = true
	if sim.rub_n == _gc_rub:
		return
	if not rebind and now_ms - _gc_last_ms < GC_HOLD_MS:
		return
	_gc_rub = sim.rub_n
	_gc_last_ms = now_ms
	gc_redraws += 1
	_gc_node.cells = CityDraw.rubble_cells(sim)
	_gc_node.queue_redraw()
	_gc_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


class _GroundDraw extends Node2D:
	var sim
	var k := 10.0
	var plan: Dictionary = {}
	var base := Color(0.3, 0.4, 0.2)
	var pal_i := 0
	var low := false
	var board := false
	var decals := true
	var g2 := false   # the ground pass: the fields are the board shader's (game/field_sdf.gd), not decals
	var cells := PackedInt32Array()

	func _draw() -> void:
		if decals:
			CityDraw.draw_surround(self, plan, k, Vector2.ZERO, base, pal_i, low, board, g2)
		CityDraw.draw_sea_passage(self, sim, k, Vector2.ZERO)
		if not cells.is_empty():
			CityDraw.draw_rubble(self, sim, cells, k, Vector2.ZERO, false)


func _paths() -> void:
	var cl = battle.city
	if cl == null or terrain_mat == null:
		return
	var pn: Sprite2D = cl.paths_node
	var a: float = cl.paths_alpha if pn != null and pn.visible else 0.0
	if pn != null and pn.texture != _paths_tex:
		_paths_tex = pn.texture
		terrain_mat.set_shader_parameter("paths_tex", _paths_tex)
		var tsz := _paths_tex.get_size() * pn.scale
		terrain_mat.set_shader_parameter("paths_rect", Vector4(pn.position.x, pn.position.y, tsz.x, tsz.y))
		terrain_mat.set_shader_parameter("paths_period", ppm * 0.9)
	terrain_mat.set_shader_parameter("paths_alpha", a)


func _probe() -> void:
	var best := -1
	for u in sim.n_units:
		if sim.u_alive[u] > 0 and (best < 0 or sim.u_alive[u] > sim.u_alive[best]):
			best = u
	if best < 0:
		return
	men_mmi.layers |= PROBE_LAYER
	if figures != null:
		figures.set_probe(true)   # (the figures hide the biggest unit's cards: the probe must see them draw)
	var vp := SubViewport.new()
	vp.size = Vector2i(PROBE_PX, PROBE_PX)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var pc := Camera3D.new()
	pc.projection = Camera3D.PROJECTION_ORTHOGONAL
	pc.size = 64.0
	pc.cull_mask = PROBE_LAYER
	pc.near = 1.0
	pc.far = 2000.0
	var w := Vector2(sim.u_cx[best], sim.u_cy[best]) / 1024.0
	var c := Vector3(w.x, BoardView.ground_m(w * ppm), w.y)
	pc.transform = Transform3D(cam.transform.basis, c + cam.transform.basis.z * 300.0)
	vp.add_child(pc)
	add_child(vp)
	pc.make_current()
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
	men_mmi.layers &= ~PROBE_LAYER
	if figures != null:
		figures.set_probe(false)
	if ("--v3d-probe-fail" in SoldierLayer._launch_args() or "--v3d-probe-fail=1" in SoldierLayer._launch_args()) and men_mat.shader in [MEN_SHADER, MEN_SHADER_ANIM]:
		drawn = 0
	probe_drawn = drawn
	var men := int(sim.u_alive[best])
	var path := "v3d-cpu" if men_mat.shader in [MEN_SHADER_CPU, MEN_SHADER_CPU_ANIM] else "v3d-gpu"
	print("V3D_PROBE drawn=%d men=%d path=%s" % [drawn, men, path])
	var sl = battle.soldiers
	if sl != null:
		sl.probed.emit(drawn, men, path)
	if drawn == 0 and men > 0 and figures != null:
		# (the figures drew nothing where the cards of their sets are hidden: back to the cards, then the probe again on them)
		print("FIGURES3D dropped: the probe saw no figure")
		figures.drop()
		figures = null
		sl.figs = null
		_probe_frames = 0
	elif drawn == 0 and men > 0 and men_mat.shader in [MEN_SHADER, MEN_SHADER_ANIM]:
		_use_compatible()
		if SoldierLayer.forced_path() == "":
			SoldierLayer.save_pref("cpu")
		_probe_frames = 0
	elif (ghost_mmi != null or (figures != null and not figures.ghosts.is_empty())) and "--ghost-probe" in SoldierLayer._launch_args():
		_ghost_probe.call_deferred()


## Testing aid (--ghost-probe, or ?ghost-probe on the web; tools webcheck -ghost): does the stencil test work on the main
## framebuffer? Prints the context's stencil attributes (web), then pauses and compares the frame with the ghost pass shown and
## hidden around each own unit on screen that is in the open (the men's pass wrote stencil 1 under them, so the ghost must
## leave them alone): "GHOST_PROBE units=N worst_frac=F ..." (F = share of the patch's pixels that changed by more than 0.12; control_changed = the same count with the men's pass hidden, where the ghost must show).
## (the probe's switches: the cards' ghost and the figures' ghost together; the men's pass: the cards and the figures)
func _probe_ghost(on: bool) -> void:
	if ghost_mmi != null:
		ghost_mmi.visible = on
	if figures != null:
		for k in figures.ghosts:
			(figures.ghosts[k] as MultiMeshInstance3D).visible = on


func _probe_men(on: bool) -> void:
	men_mmi.visible = on
	if figures != null:
		figures.set_men_visible(on)


func _ghost_probe() -> void:
	var r: Dictionary = await ghost_probe_measure(true)
	print("GHOST_PROBE units=%d worst_frac=%.3f changed=%d control_changed=%d men_px=%d drift=%d" % [r["units"], r["worst"], r["changed"], r["control"], r["men_px"], r["drift"]])


## The probe's comparison as numbers: units, worst share, changed, control, men_px, and drift (the pixels that differ between two
## ghost-hidden frames taken four frames apart: animation or noise, not the ghost). `zoom` is the probe's close zoom.
func ghost_probe_measure(first := false, zoom := 4.0) -> Dictionary:
	if first and OS.has_feature("web"):
		var at = JavaScriptBridge.eval("(function(){var c=document.getElementById('canvas');var g=c&&c.getContext('webgl2');" +
			"if(!g)return 'no webgl2';var a=g.getContextAttributes();return 'stencil='+a.stencil+' depth='+a.depth+' bits='+g.getParameter(g.STENCIL_BITS);})()", true)
		print("GHOST_PROBE context ", at)
	battle._set_paused(true)
	for u in sim.n_units:   # close on the first own unit: at the opening zoom a man is a pixel or two
		if sim.u_alive[u] >= 10 and (sim.u_side[u] & 1) == (battle.soldiers.viewer_side & 1) and sim.u_cls[u] != 5:
			battle.hud.visible = false
			battle._zoom_at(battle.get_viewport_rect().size * 0.5, zoom / battle.camera.zoom.x)
			battle._cam_to(Vector2(sim.u_cx[u], sim.u_cy[u]) / 1024.0 * ppm)
			break
	for i in 12:
		await RenderingServer.frame_post_draw
	var vp := get_viewport()
	_probe_ghost(false)
	for i in 4:
		await RenderingServer.frame_post_draw
	var off := vp.get_texture().get_image()
	for i in 4:
		await RenderingServer.frame_post_draw
	var off2 := vp.get_texture().get_image()
	_probe_ghost(true)
	for i in 4:
		await RenderingServer.frame_post_draw
	var on := vp.get_texture().get_image()
	# The positive control: with the men's pass hidden nothing writes stencil, so the ghost must show where the men stand.
	_probe_men(false)
	_probe_ghost(false)
	for i in 4:
		await RenderingServer.frame_post_draw
	var c_off := vp.get_texture().get_image()
	_probe_ghost(true)
	for i in 4:
		await RenderingServer.frame_post_draw
	var c_on := vp.get_texture().get_image()
	_probe_men(true)
	var sz := off.get_size()
	var units := 0
	var worst := 0.0
	var total_changed := 0
	var ctl_changed := 0
	var men_px := 0
	var drift := 0
	for u in sim.n_units:
		if sim.u_alive[u] < 10 or (sim.u_side[u] & 1) != (battle.soldiers.viewer_side & 1) or sim.u_cls[u] == 5:
			continue
		var w := Vector2(sim.u_cx[u], sim.u_cy[u]) / 1024.0
		var p3 := Vector3(w.x, BoardView.ground_m(w * ppm) + 1.0, w.y)
		if cam.is_position_behind(p3):
			continue
		var q := cam.unproject_position(p3)
		if q.x < 40 or q.y < 40 or q.x > sz.x - 40 or q.y > sz.y - 40:
			continue
		units += 1
		var n := 0
		var ch := 0
		for dy in range(-16, 17, 2):
			for dx in range(-16, 17, 2):
				var x := int(q.x) + dx
				var y := int(q.y) + dy
				var a := on.get_pixel(x, y)
				var b := off.get_pixel(x, y)
				n += 1
				var d2 := off2.get_pixel(x, y)
				if absf(d2.r - b.r) + absf(d2.g - b.g) + absf(d2.b - b.b) > 0.02:
					drift += 1
				var cm := c_off.get_pixel(x, y)
				if absf(cm.r - b.r) + absf(cm.g - b.g) + absf(cm.b - b.b) > 0.02:
					men_px += 1
				var ca := c_on.get_pixel(x, y)
				var cb := c_off.get_pixel(x, y)
				if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.02:
					ctl_changed += 1
				if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.02:
					ch += 1
		total_changed += ch
		worst = maxf(worst, float(ch) / float(n))
	return {"units": units, "worst": worst, "changed": total_changed, "control": ctl_changed, "men_px": men_px, "drift": drift}


## The compatible shaders from now on (the coarse lift grid in every vertex stage; the board keeps its mesh this battle).
func _use_compatible() -> void:
	BoardView.use_grid()
	BoardView.vtf_off = true   # (the footprints' stamp reads its ring texture in a vertex stage: off on this path)
	_drop_ghost()
	if figures != null:
		figures.drop()   # (the bone texture is read in the vertex stage: the cards on the compatible path)
		figures = null
		battle.soldiers.figs = null
	men_mat.shader = MEN_SHADER_CPU_ANIM if SpriteOb.anim else MEN_SHADER_CPU
	_anim_drop()   # (the compatible path draws today's frames unless the animation set was forced on)
	base_mat.shader = BASE_SHADER_CPU
	pr_mat.shader = PR_SHADER_CPU
	for e in kits:
		((e[1] as MultiMeshInstance3D).material_override as ShaderMaterial).shader = KIT_SHADER_CPU
	for m in [men_mat, base_mat, pr_mat]:
		BoardView.apply(m)
	for km in kit_meshes:
		km["rev"] = -1   # (the meshes on the coarse grid's ground)


## The soldiers' path now in use, for telemetry: "gpu" (vertex texture reads) or "cpu" (the compatible shaders).
func path_name() -> String:
	return "cpu" if men_mat != null and men_mat.shader in [MEN_SHADER_CPU, MEN_SHADER_CPU_ANIM] else "gpu"


## Graphics went Low during the battle (Auto's first-seconds measurement, game/terrain_layer.gd, which keeps running while that
## layer is hidden in 3D): what Low trims here follows now: the lamp's shadows (the board's painted hill shade instead), the Low
## board look, the ground decals, the flash lights, the weather's precipitation and lightning. The kit meshes, the board's mesh
## cap and the footprints' window are sized once per battle and change at the next one.
func apply_quality() -> void:
	if not Quality.is_low():
		return
	if dress != null:
		dress.queue_free()
		mesh_mats.erase(dress.mat)
		dress = null
		for km in kit_meshes:
			km["rev"] = -1   # (the plaza's well comes back at the next refresh)
	if plants != null:
		# (the models off, the cards back, the ground's crown discs under them)
		mesh_mats.erase(plants.mat)
		card_mats.erase(plants.mat)
		plants.queue_free()
		plants = null
		if tree_mmi != null:
			tree_mmi.visible = true
		if terrain_mat != null:
			terrain_mat.set_shader_parameter("crown_discs", 1.0)
	if bridge != null:
		bridge.apply_quality()
	_anim_drop()
	_drop_ghost()
	if shadows and not "--v3d-shadows=1" in OS.get_cmdline_user_args():
		set_shadows(false)
	if base_mat != null:
		base_mat.set_shader_parameter("low", 1.0)
	if _gc_node != null and not _gc_node.low:
		_gc_node.low = true
		_gc_node.queue_redraw()
	if fx != null and fx.has_method("drop_lights"):
		fx.drop_lights()
	if wx != null and wx.has_method("apply_quality"):
		wx.apply_quality()
	var wl = battle.get("wx_layer") if battle != null else null
	if wl != null:
		wl.set("low", true)


## The animation pages landed (game/anim_pack.gd): the men change to the animation frames, if the battle still wants them.
func _anim_fetched(ok: bool) -> void:
	if not ok or not is_instance_valid(self) or men_mat == null or SpriteOb.anim:
		print("ANIM_SET fetch failed")
		return
	if not SpriteOb.want_anim(not BoardView.vtf_off, Quality.is_low()) or not SpriteOb.enable_anim():
		return
	var cpu: bool = men_mat.shader in [MEN_SHADER_CPU, MEN_SHADER_CPU_ANIM]
	men_mat.shader = MEN_SHADER_CPU_ANIM if cpu else MEN_SHADER_ANIM
	if ghost_mat != null:
		ghost_mat.shader = GHOST_SHADER_ANIM
	for m in [men_mat, ghost_mat]:
		if m != null:
			SpriteOb.apply_sheets(m)
			m.set_shader_parameter("ob_cell", SpriteOb.cells)
			m.set_shader_parameter("ob_cell2", SpriteOb.cells2)
			m.set_shader_parameter("ob_maxf", float(SpriteOb.max_frames))
			m.set_shader_parameter("ob_tab", SpriteOb.tab)
	print("ANIM_SET on pages=%d (fetched)" % SpriteOb.anim_pages)


## The animation set off (Graphics went Low, or the compatible path took over): the extra pages are freed, the men's shader goes to
## the base variant and the counts to zero, so the next frame draws today's frames. Not when --anim-pilot=1 forces it on.
func _anim_drop() -> void:
	if not SpriteOb.anim or SpriteOb.forced == 1:
		return
	SpriteOb.disable_anim()
	if men_mat != null:
		var cpu: bool = men_mat.shader in [MEN_SHADER_CPU, MEN_SHADER_CPU_ANIM]
		men_mat.shader = MEN_SHADER_CPU if cpu else MEN_SHADER
		men_mat.set_shader_parameter("ob_cell", SpriteOb.cells)
		men_mat.set_shader_parameter("ob_cell2", SpriteOb.cells2)
		men_mat.set_shader_parameter("ob_maxf", float(SpriteOb.max_frames))
		men_mat.set_shader_parameter("ob_tab", SpriteOb.tab)
	if ghost_mat != null:
		ghost_mat.shader = GHOST_SHADER
		ghost_mat.set_shader_parameter("ob_cell", SpriteOb.cells)
		ghost_mat.set_shader_parameter("ob_cell2", SpriteOb.cells2)
		ghost_mat.set_shader_parameter("ob_maxf", float(SpriteOb.max_frames))
		ghost_mat.set_shader_parameter("ob_tab", SpriteOb.tab)


## The ghost off (Graphics Low, the compatible soldiers path): its instance leaves the scene, the men's stencil write stays (cheap).
func _drop_ghost() -> void:
	if figures != null:
		figures.drop_ghost()
	if ghost_mmi != null:
		ghost_mmi.queue_free()
		card_mats.erase(ghost_mat)
		tick_mats.erase(ghost_mat)
		ghost_mmi = null
		ghost_mat = null


func set_shadows(on: bool) -> void:
	shadows = on
	lamp.shadow_enabled = on
	if siege != null:
		siege.set_shadows(on)
	if fort != null:
		fort.set_shadows(on)
	if walls != null:
		walls.set_shadows(on)
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("fake_lamp", 0.0 if on else 1.0)


func _process(delta: float) -> void:
	if _probe_frames >= 0:
		_probe_frames += 1
		if _probe_frames >= PROBE_FRAMES:
			_probe_frames = -1
			if DisplayServer.get_name() != "headless" and men_mmi != null:
				_probe()
	if lamp_yaw < -999.0:
		set_lamp(BoardView.yaw)   # (the first frame: the battle has set its opening view)
	sync_camera()
	if wx != null:
		wx.update(delta)
	if fx != null:
		fx.update()
	if camp != null:
		camp.update()
	refresh_kit()
	_paths()
	_ground_canvas_refresh()
	var sl = battle.soldiers if battle != null else null
	if sl != null and sim != null:
		var a: float = sl.alpha
		var now := float(sim.tick) - 1.0 + a
		for m in tick_mats:
			m.set_shader_parameter("alpha", a)
			m.set_shader_parameter("now", now)
