extends Node3D
## 3D figures, the pilot (2026-11-19; docs/design/art_pipeline.md "3D figures: the pilot"; the owner: "I also may want to commit to just all 3d
## models now that your modeling is so much better ... full 3d may look better", "Yeah let's try it out"). A unit type's men drawn as real
## low-poly figures in place of their cards: a MultiMesh per unit and LOD (one draw call each), one rigid transform per bone and action
## frame in a small half-float texture (tools/sprites/export_fig3d.py, figures3d_res.gd -> assets/figures3d/west.res), no skinning.
## View only: it reads the soldier layer's CPU-fed buffer (the men's positions, facing, state, flags, palette and index the card shader reads)
## and writes nothing to the sim; nothing here is hashed. On by default since 2026-11-22 (`--soldiers=cards` / `?soldiers=cards` or the Figures setting "Cards" keep the cards; `--soldiers=model` forces them on), in the 3D view
## where the vertex stage reads a texture (vtf_ok: the compatible path keeps the cards). The units
## whose sprite set the pack holds (today: the musketeers set, sim rows with `sprite_set` 16) draw as models, every other man keeps his card;
## the cards of the models' sets are hidden by `fig_hide` in the card shader (soldiers3d.gdshaderinc), the ghost too.
## LOD by the zoom as the plants (set_zoom from View3D.sync_camera): the hero figure when a man is over HERO_PX pixels tall on screen, the
## far one under FAR_PX, the mid one between (the kit's figures, tools/sprites/fig3d_kit.py: about 1,300 / 550 / 120 triangles).
## Shadows: off by default (`--figures-shadow=1`, or `shadow_on`): the lamp's shadow of a card is the card's, not the model's, so the model men
## cast none unless asked.

const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const SideView := preload("res://game/side_view.gd")
const BoardView := preload("res://game/board_view.gd")
const SoldierLayer := preload("res://game/soldier_layer.gd")
const Quality := preload("res://game/quality.gd")
const SHADER := preload("res://game/figures3d.gdshader")
const STENCIL_LINE := "stencil_mode write, compare_always, 1;"
const PATH := "res://assets/figures3d/west.res"

## A man's height on screen (px) under which the far figure draws, and the band either side that holds the tier (no flicker).
const FAR_PX := 26.0
## ... and (a pack with three details: the kit's figures) over which the hero figure draws, the mid one between.
const HERO_PX := 56.0
const HYST := 0.08
## The miniature look's outline: this many pixels wide on a 720 px high screen (it scales with the screen).
const OL_PX := 1.0
## A standing man is this tall (m of ground across the screen's height units: the figure is 1.97 m, seen at the 40 degree elevation).
const MAN_SCREEN_M := 1.5
## A melee twin's kind, as the cards' (sprite_ob.gd _collect: every melee set is kind 3).
const TWIN_KIND := 3
## Set ids the hide mask holds (fig_hide in soldiers3d.gdshaderinc: 4 lanes of 24 bits).
const HIDE_MAX := 96

static var force_off := false     # (a test's switch)
static var force_on := false      # (a test's switch: as --soldiers=model)
static var force_tier := -1       # (a test's switch: as --figures-tier=N)
static var force_mini := -1       # (a test's switch: as --figures-look=mini (1) or none (0))
static var _ol_shader: Shader
static var _ghost_shader: Shader
static var _pack: ArrayMesh
static var _meta := {}

var view
var sl
var mats: Dictionary = {}         # unit key -> ShaderMaterial
var mmis: Dictionary = {}         # unit key -> [MultiMeshInstance3D of each detail, near to far]
var runs: Dictionary = {}         # unit key -> PackedInt32Array [first man, count, ...]
var counts: Dictionary = {}       # unit key -> instances
var ols: Dictionary = {}          # unit key -> the outline's ShaderMaterial (the miniature look; the next pass of the key's material at the mid and far details)
var ghosts: Dictionary = {}       # unit key -> the ghost's MultiMeshInstance3D (the far figure's MultiMesh again, the ghost pass; none without the cards' ghost)
var ghost_mats: Dictionary = {}   # unit key -> the ghost's ShaderMaterial
var engine_keys: Dictionary = {}  # unit key -> true: its figures are an engine's (artillery: the instances come after the men)
var sets: Dictionary = {}         # unit key -> [base set id, melee set id]
var tier := 0                     # the detail showing (0 the nearest)
var tiers := 2                    # details in the pack (2: near, far; 3: hero, mid, far)
var far: bool:                    # the farthest tier showing
	get:
		return tier == tiers - 1
var men := 0                      # instances in all (one tier draws them)
var fill_us := 0                  # microseconds the last update took (benchmarks)
var shadow_on := false
var ghost_k := 0.35               # the ghost's strength (View3D.GHOST_K, faded by the zoom)
var _last := {}                   # unit key -> the buffer of the last tick (assigned again when the tier changes)
var _cam_size := 100.0
var _vp_h := 720.0


## The figures are the default (2026-11-22): off for `force_off`, `--soldiers=cards` / `?soldiers=cards` and the saved Figures setting "cards";
## `--soldiers=model` / `?soldiers=model` and `force_on` force them on over the saved setting.
static func wanted() -> bool:
	if force_off:
		return false
	if force_on:
		return true
	var args := SoldierLayer._launch_args()
	for a in args:
		if str(a) == "--soldiers=model":
			return true
	for a in args:
		if str(a) == "--soldiers=cards":
			return false
	return load_pref() != "cards"


const SETTINGS := "user://settings.cfg"


## The remembered Figures choice: "model" (3D figures, the default) or "cards".
static func load_pref() -> String:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS) != OK:
		return "model"
	return "cards" if str(cf.get_value("video", "figures", "model")) == "cards" else "model"


static func save_pref(v: String) -> void:
	var cf := ConfigFile.new()
	cf.load(SETTINGS)
	cf.set_value("video", "figures", v)
	cf.save(SETTINGS)


## `--figures-look=mini` / `?figures_look=mini` (a prototype, 2026-11-20): the painted miniature's brush (two tones, a highlight from above) and a thin dark
## line round each figure at the mid and far details.
static func look_mini() -> bool:
	if force_mini >= 0:
		return force_mini == 1
	for a in SoldierLayer._launch_args():
		if str(a) in ["--figures-look=mini", "--figures_look=mini"]:
			return true
	return false


## The outline's shader: this file's own code with the front faces culled and FIG_OUTLINE defined (the hull pushed out, a flat dark paint).
static func outline_shader() -> Shader:
	if _ol_shader == null:
		_ol_shader = Shader.new()
		_ol_shader.code = SHADER.code.replace("cull_back, world_vertex_coords;", "cull_front, world_vertex_coords;\n#define FIG_OUTLINE").replace(STENCIL_LINE, "")
	return _ol_shader


## The ghost's shader (2026-11-25; docs/design/art_pipeline.md "The figures' ghost"): this file's code again, unshaded and transparent, no depth test,
## drawing only where the figures' pass left the stencil unset (the cards' ghost's test), and writing the stencil itself so the pieces of one man and
## the men on one another do not blend twice.
static func ghost_shader() -> Shader:
	if _ghost_shader == null:
		_ghost_shader = Shader.new()
		_ghost_shader.code = SHADER.code.replace("render_mode diffuse_lambert, specular_disabled, cull_back, world_vertex_coords;", "render_mode unshaded, cull_back, world_vertex_coords, blend_mix, depth_test_disabled, depth_draw_never;\n#define FIG_GHOST").replace(STENCIL_LINE, "stencil_mode read, write, compare_not_equal, 1;")
	return _ghost_shader


## The outline's width now (m): OL_PX pixels of a 720 px high screen.
func _ol_m() -> float:
	return OL_PX * _cam_size / 720.0


## The nearest tier allowed (0 hero ... tiers - 1 far): `--figures-tier=N` / `?figures_tier=N` (0, 1 or 2) says, else Graphics Low never
## draws the hero figure of a pack with three details (the mid one is the nearest), else 0.
static func max_tier_cap(n_tiers: int) -> int:
	var n := force_tier
	if n < 0:
		for a in SoldierLayer._launch_args():
			var t := str(a)
			if t.begins_with("--figures-tier=") or t.begins_with("--figures_tier="):
				var v := t.get_slice("=", 1)
				if v.is_valid_int():
					n = int(v)
	if n < 0:
		n = 1 if (n_tiers >= 3 and Quality.is_low()) else 0
	return clampi(n, 0, maxi(n_tiers - 1, 0))


## The value of `fig_hide` for these sprite set ids (0..95; others ignored): bit (s % 24) of lane (s / 24).
static func hide_value(ids: Array) -> Vector4i:
	var v := Vector4i.ZERO
	for s in ids:
		var i := int(s)
		if i > 0 and i < HIDE_MAX:
			v[i / 24] |= 1 << (i % 24)
	return v


static func pack_ok() -> bool:
	if _pack == null:
		if not ResourceLoader.exists(PATH):
			return false
		_pack = load(PATH) as ArrayMesh
		if _pack == null or not _pack.has_meta("units"):
			_pack = null
			return false
		_meta = _pack.get_meta("units")
	return not _meta.is_empty()


## The bone texture is read in the vertex stage, as the lift field is: not on a device that failed that (the view's compatible fallback,
## BoardView.vtf_off: the compatible path forced with `--soldiers=cpu` or remembered as the saved preference; `--soldiers=model` itself
## stands for the texture path, SoldierLayer.forced_path) the cards stay there.
static func vtf_ok() -> bool:
	return not BoardView.vtf_off and SoldierLayer.forced_path() != "cpu"


static func unit_keys() -> Array:
	return _meta.keys() if pack_ok() else []


static func info(key: String) -> Dictionary:
	return _meta.get(key, {}) if pack_ok() else {}


## The figures' MultiMeshes for the men of `p_view`'s battle; false (nothing drawn, no card hidden) when the pack is missing, no unit of it is in
## the battle, or the vertex stage cannot read a texture.
func setup(p_view, p_sl) -> bool:
	view = p_view
	sl = p_sl
	if not pack_ok() or sl == null or not vtf_ok():
		return false
	shadow_on = "--figures-shadow=1" in SoldierLayer._launch_args()
	var aabb := AABB(Vector3(-60.0, view.ground_lo - 20.0, -60.0), Vector3(view.field_m.x + 120.0, view.ground_hi - view.ground_lo + 80.0, view.field_m.y + 120.0))
	for key in _meta:
		var base := SpriteAtlas.SETS.find(key) + 1
		if base <= 0:
			continue
		var rr := _collect(key, false)
		if rr.is_empty():
			# (an ENGINE figure, 2026-11-20: the pack's guns; the key's runs come from the engine instances)
			rr = _collect(key, true)
			if rr.is_empty():
				continue
			engine_keys[key] = true
		_build_key(key, rr, aabb)
	if mats.is_empty():
		return false
	_apply_hide()
	# the nearest detail allowed (Graphics Low, --figures-tier=N)
	tier = max_tier_cap(tiers)
	for key in mmis:
		_show_tier(key)
	return true


## The runs [first, count, ...] of the instances of pack key `key`: the men's (engine false) or the engines' (first >= sim.n, their look
## the engine set + 64 x palette: soldier_layer.gd _unit_elook) that draw its set.
func _collect(key: String, engine: bool) -> PackedInt32Array:
	var rr := PackedInt32Array()
	var base := SpriteAtlas.SETS.find(key) + 1
	var n: int = sl.sim.n
	for r in range(0, sl._runs.size(), 3):
		var first: int = sl._runs[r]
		var u: int = sl._runs[r + 2]
		if engine:
			if first >= n and u >= 0 and (sl._unit_elook[u] & 63) == base:
				rr.append(first)
				rr.append(sl._runs[r + 1])
		elif first < n and (sl._unit_look[u] & 63) == base:
			rr.append(first)
			rr.append(sl._runs[r + 1])
	return rr


static func _total(rr: PackedInt32Array) -> int:
	var t := 0
	for q in range(1, rr.size(), 2):
		t += rr[q]
	return t


## One key's material and its MultiMesh per detail (instance counts from the runs).
func _build_key(key: String, rr: PackedInt32Array, aabb: AABB) -> void:
	var e: Dictionary = _meta[key]
	var base := SpriteAtlas.SETS.find(key) + 1
	var mel := SideView.set_id(str(e.get("bay", ""))) if str(e.get("bay", "")) != "" else 0
	var total := _total(rr)
	runs[key] = rr
	counts[key] = total
	sets[key] = [base, mel]
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	BoardView.apply(mat)
	mat.set_shader_parameter("fig_tex", e["tex"])
	var acts := PackedVector4Array()
	var af: PackedFloat32Array = e["acts"]
	for q in range(0, af.size(), 4):
		acts.append(Vector4(af[q], af[q + 1], af[q + 2], af[q + 3]))
	mat.set_shader_parameter("fig_act", acts)
	mat.set_shader_parameter("fig_slots", float(e["slots"]))
	mat.set_shader_parameter("fig_sets", Vector2(float(base), float(mel) if mel > 0 else -1.0))   # (no twin: variant 1 never matches a man)
	mat.set_shader_parameter("fig_kinds", Vector2(float(int(e.get("kind", 0))), float(TWIN_KIND)))
	mat.set_shader_parameter("fig_guard", float(int(e.get("guard", 0))))
	# an engine's figure is every gun alike: no height or build, no hair or skin, no hat, no per-man random (its facing, state and frame are the instance's)
	mat.set_shader_parameter("fig_var", 0.0 if engine_keys.has(key) else 1.0)
	mat.set_shader_parameter("ppm", view.ppm)
	mat.set_shader_parameter("px_per_unit", view.ppm / 1024.0)
	mat.set_shader_parameter("pal_tex", SoldierLayer.palette_texture())
	mat.set_shader_parameter("anim_on", 1.0 if sl.animate else 0.0)
	mats[key] = mat
	if look_mini():
		mat.set_shader_parameter("fig_mini", 1.0)
		var ol := mat.duplicate() as ShaderMaterial
		ol.shader = outline_shader()
		ol.set_shader_parameter("fig_ol", _ol_m())
		ols[key] = ol
		view.mesh_mats.append(ol)
		view.tick_mats.append(ol)
	var pair: Array = []
	var surf: Array = e.get("lods", [e["near"], e["far"]])
	tiers = maxi(tiers, surf.size())
	for lod in surf.size():
		var am := ArrayMesh.new()
		var sf := int(surf[lod])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _pack.surface_get_arrays(sf), [], {}, (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = am
		mm.instance_count = total
		mm.custom_aabb = aabb
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow_on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = "fig3d_%s_%s" % [key, "far" if lod == surf.size() - 1 else ("near" if lod == 0 else "mid")]
		mi.visible = lod == 0   # (the tier is set by the caller)
		add_child(mi)
		pair.append(mi)
	mmis[key] = pair
	if ghost_wanted():
		_build_ghost(key, mat, (pair[pair.size() - 1] as MultiMeshInstance3D).multimesh)
	men += total
	view.mesh_mats.append(mat)
	view.tick_mats.append(mat)


## The cards' ghost's gates (View3D: Graphics High, a viewer's side, no `--ghost=0`); the cards' compatible-path gate (the coarse lift grid)
## does not apply: the figures' own pass writes the stencil, on any lift path.
func ghost_wanted() -> bool:
	return not Quality.is_low() and sl.viewer_side >= 0 and not ("--ghost=0" in SoldierLayer._launch_args())


## The ghost of a key: the far figure's MultiMesh drawn again by the ghost shader (the far detail at every zoom: a silhouette needs no more),
## the viewer's living men only. 
func _build_ghost(key: String, mat: ShaderMaterial, mm: MultiMesh) -> void:
	var gm := mat.duplicate() as ShaderMaterial
	gm.shader = ghost_shader()
	gm.set_shader_parameter("own_side", float(sl.viewer_side & 1))
	gm.set_shader_parameter("ghost_k", ghost_k)
	gm.set_shader_parameter("fig_blend", 0.0)
	var gi := MultiMeshInstance3D.new()
	gi.multimesh = mm
	gi.material_override = gm
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi.name = "fig3d_%s_ghost" % key
	add_child(gi)
	ghosts[key] = gi
	ghost_mats[key] = gm
	view.mesh_mats.append(gm)
	view.tick_mats.append(gm)


## The figures' men's pass shown or hidden (the ghost's probe, game/view3d.gd _ghost_probe: the ghost alone where nothing writes stencil).
func set_men_visible(on: bool) -> void:
	for key in mmis:
		if on:
			_show_tier(key)
		else:
			for mi in mmis[key]:
				(mi as MultiMeshInstance3D).visible = false


## The ghost's strength now (View3D.sync_camera, as the cards').
func set_ghost_k(k: float) -> void:
	ghost_k = k
	for key in ghost_mats:
		(ghost_mats[key] as ShaderMaterial).set_shader_parameter("ghost_k", k)


## The ghost off (the cards' ghost dropped: Graphics Low, the compatible path).
func drop_ghost() -> void:
	for key in ghosts:
		(ghosts[key] as MultiMeshInstance3D).queue_free()
		view.mesh_mats.erase(ghost_mats[key])
		view.tick_mats.erase(ghost_mats[key])
	ghosts.clear()
	ghost_mats.clear()


## The cards of these sets (every model unit's base and twin) are hidden in the men's pass (and the ghost's); engines pass the same
## test (the card shader's `set` is the instance's look, an engine's the engine set).
func _apply_hide() -> void:
	var ids := []
	for key in sets:
		ids.append_array(sets[key])
	var hid := hide_value(ids)
	for m in [view.men_mat, view.ghost_mat]:
		if m != null:
			m.set_shader_parameter("fig_hide", hid)


## Engines were left on the field or taken up (soldier_layer.gd _refresh_engines: the runs changed): the engine keys' runs and
## instance counts again (the men's keys are never touched). Rare: a plain rebuild.
func engines_changed() -> void:
	if sl == null or not pack_ok():
		return
	var aabb := AABB(Vector3(-60.0, view.ground_lo - 20.0, -60.0), Vector3(view.field_m.x + 120.0, view.ground_hi - view.ground_lo + 80.0, view.field_m.y + 120.0))
	var made := false
	for key in _meta:
		if SpriteAtlas.SETS.find(key) < 0:
			continue
		var is_eng := engine_keys.has(key)
		if mats.has(key) and not is_eng:
			continue
		var rr := _collect(key, true)
		if rr.is_empty() and not is_eng:
			continue
		_last.erase(key)
		if not mats.has(key):
			engine_keys[key] = true
			_build_key(key, rr, aabb)
			made = true
			continue
		men -= int(counts.get(key, 0))
		var total := _total(rr)
		if rr.is_empty():
			runs.erase(key)
			sets.erase(key)
			counts.erase(key)
		else:
			runs[key] = rr
			counts[key] = total
			sets[key] = [SpriteAtlas.SETS.find(key) + 1, 0]
		men += total
		for mi in mmis[key]:
			((mi as MultiMeshInstance3D).multimesh as MultiMesh).instance_count = total
	_apply_hide()
	if made:
		for key in mmis:
			_show_tier(key)


## The tier of a unit's own meshes for the global tier: a unit with fewer details than the pack's most keeps its far one last.
func _eff(key: String, t: int) -> int:
	var n: int = (mmis[key] as Array).size() if mmis.has(key) else tiers
	if t >= tiers - 1:
		return n - 1
	return mini(t, maxi(n - 2, 0))


func _show_tier(key: String) -> void:
	var row: Array = mmis[key]
	var q := _eff(key, tier)
	for i in row.size():
		(row[i] as MultiMeshInstance3D).visible = i == q
	# no frame blend where a man is too small to show it: the far figure, and the mid one on Graphics Low (the blend doubles the bone fetches)
	var blend := 0.0 if (tier >= tiers - 1 or (q >= 1 and (q == row.size() - 1 or Quality.is_low()))) else 1.0
	(mats[key] as ShaderMaterial).set_shader_parameter("fig_blend", blend)
	if ols.has(key):
		(ols[key] as ShaderMaterial).set_shader_parameter("fig_blend", blend)
	if ols.has(key):
		(mats[key] as ShaderMaterial).next_pass = ols[key] if q >= 1 or row.size() == 1 else null   # (no line round the hero figure)
	if _last.has(key):
		(row[q] as MultiMeshInstance3D).multimesh.buffer = _last[key]
		_fill_ghost(key, row, q)


## The ghost draws the far figure at every zoom: when another detail shows, the far MultiMesh gets the rows too (one more buffer copy).
func _fill_ghost(key: String, row: Array, q: int) -> void:
	if ghosts.has(key) and q != row.size() - 1:
		(row[row.size() - 1] as MultiMeshInstance3D).multimesh.buffer = _last[key]


## The rows of the models' units out of the soldier layer's buffer (12 floats a man), once a tick; each unit's MultiMesh of the tier showing.
func update(buf: PackedFloat32Array) -> void:
	var t0 := Time.get_ticks_usec()
	for key in runs:
		var rr: PackedInt32Array = runs[key]
		var out := PackedFloat32Array()
		if rr.size() == 2:
			out = buf.slice(rr[0] * 12, (rr[0] + rr[1]) * 12)
		else:
			for q in range(0, rr.size(), 2):
				out.append_array(buf.slice(rr[q] * 12, (rr[q] + rr[q + 1]) * 12))
		_last[key] = out
		var row: Array = mmis[key]
		var q := _eff(key, tier)
		(row[q] as MultiMeshInstance3D).multimesh.buffer = out
		_fill_ghost(key, row, q)
	fill_us = Time.get_ticks_usec() - t0


## The tier by the zoom: cam_size is the metres of ground across the screen's height (the camera is orthogonal), vp_h the screen's height in px.
func set_zoom(cam_size: float, vp_h: float) -> void:
	_cam_size = cam_size
	_vp_h = vp_h
	for key in ols:
		(ols[key] as ShaderMaterial).set_shader_parameter("fig_ol", _ol_m())
	var mpx := MAN_SCREEN_M * vp_h / maxf(cam_size, 0.001)
	var th: Array = [HERO_PX, FAR_PX] if tiers == 3 else [FAR_PX]
	var want := tier
	while want < tiers - 1 and mpx < float(th[want]) * (1.0 - HYST):
		want += 1
	var cap := max_tier_cap(tiers)
	want = maxi(want, cap)
	while want > cap and mpx > float(th[want - 1]) * (1.0 + HYST):
		want -= 1
	if want != tier:
		tier = want
		for key in mmis:
			_show_tier(key)


## The view's self-check draws the men in a small offscreen viewport (View3D._probe): the figures on that visibility layer meanwhile.
func set_probe(on: bool) -> void:
	for key in mmis:
		for mi in mmis[key]:
			if on:
				(mi as MultiMeshInstance3D).layers |= 1 << 19
			else:
				(mi as MultiMeshInstance3D).layers &= ~(1 << 19)


## A man's height on screen now (px).
func man_px() -> float:
	return MAN_SCREEN_M * _vp_h / maxf(_cam_size, 0.001)


func set_shadows(on: bool) -> void:
	shadow_on = on
	for key in mmis:
		for mi in mmis[key]:
			(mi as MultiMeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Triangles one pass draws with the tier showing (the near figure x the men, or the far).
func tris_drawn() -> int:
	var t := 0
	for key in counts:
		t += int(counts[key]) * int((_meta[key]["tris"] as Array)[_eff(key, tier)])
	return t


## Vertices one pass draws with the tier showing (each key's mesh of that tier x its men: the welded count; the vertex stage runs once a vertex).
func verts_drawn() -> int:
	var t := 0
	for key in counts:
		var mi := (mmis[key] as Array)[_eff(key, tier)] as MultiMeshInstance3D
		t += int(counts[key]) * (mi.multimesh.mesh as ArrayMesh).surface_get_array_len(0)
	return t


## The cards back (the models' sets shown again) and the models gone.
func drop() -> void:
	for m in [view.men_mat, view.ghost_mat]:
		if m != null:
			m.set_shader_parameter("fig_hide", Vector4i.ZERO)
	for key in mats:
		view.mesh_mats.erase(mats[key])
		view.tick_mats.erase(mats[key])
	drop_ghost()
	for key in ols:
		view.mesh_mats.erase(ols[key])
		view.tick_mats.erase(ols[key])
	queue_free()
