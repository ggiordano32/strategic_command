extends SceneTree
## The ground pass (game/ground2.gd, terrain_body.gdshaderinc, terrain3d.gdshader, city_streets.gd; docs/design/art_pipeline.md "The ground
## pass"): windowed.  godot --path . --script res://tests/ground2_test.gd   (RESULT: PASS / FAIL)
##  - on: the board's tile array holds 8 layers of 512 px, `ground2` and `g2_streets` are set, a town with a plaza sets `plaza_m`;
##    off: the old 5 x 256 array and none of those; the flat views (top, oblique) never switch it on
##  - the street texture holds soft values with the switch on (more than 16 distinct levels in R, G and A) and the old texture with it off
##  - a field map without a town sets neither the street uniforms nor the plaza
##  - `crown_discs` exists on the ground shader, defaults to 1.0, and can be set to 0.0
##  - the second pass (2026-11-16): with the switch on a town's vegmap B holds the fields as a signed distance (many levels) and A their codes (1 .. 248),
##    `g2_fa` is set, the terrain layer counts field cells and the ground canvas leaves the field decals out; a fort ring's parade ground fills the street
##    texture's B (many levels, none without the switch); with it off the vegmap's B is the old 0 / 255 mask and none of that is set; a field map without
##    fields sets no field cells; the field code's decode (game/field_sdf.gd) round-trips
##  - the tracks layer's target is black with the switch on (the leak behind the brown specks) and the project's clear colour with it off

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const UiScale := preload("res://game/ui_scale.gd")
const BattleLook := preload("res://game/battle_look.gd")
const Ground2 := preload("res://game/ground2.gd")
const TerrainLayer := preload("res://game/terrain_layer.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const CData := preload("res://campaign/cdata.gd")
const FieldSdf := preload("res://game/field_sdf.gd")

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":   # (the one way every window-only test says so: tools/run_tests.sh counts it as skipped)
		print("SKIP: needs a window")
		quit(0)
		return
	UiScale.load_settings()
	ConfirmOrders.force = "off"
	BattleLook.force = "diorama"   # (the splatted ground is the diorama look's)
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _open(sc: String, view: String, g2: int, field := false) -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	BoardView.force = view
	Ground2.force = g2
	battle = Battle.new()
	battle.scenario_id = sc
	battle.seed_value = 7
	battle.dive = false
	if field:
		CData.use_pack("west")
		var f := Scenarios.crossing(0, 5, false)
		f.erase("river")
		f["terrain"] = {"kind": 1, "seed": 5, "forest": 20, "ground": 3}
		battle.custom_scenario = f
	root.add_child(battle)
	await _f(6)


## The distinct values of a channel (0 R, 1 G, 3 A) strictly between 0 and 255 over the whole street texture.
func _levels(tex: Texture2D, ch: int) -> int:
	var img := tex.get_image()
	var seen := {}
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var v := int(round((c.r if ch == 0 else (c.g if ch == 1 else (c.b if ch == 2 else c.a))) * 255.0))
			if v > 0 and v < 255:
				seen[v] = true
	return seen.size()


## (levels strictly between 0 and 255 in channel ch of the vegmap, and the number of distinct nonzero A codes)
func _veg_stats(m: ShaderMaterial) -> Dictionary:
	var img: Image = (m.get_shader_parameter("vegmap") as Texture2D).get_image()
	var seen := {}
	var codes := {}
	var amax := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var v := int(round(c.b * 255.0))
			if v > 0 and v < 255:
				seen[v] = true
			var a := int(round(c.a * 255.0))
			if a > 0:
				codes[a] = true
				amax = maxi(amax, a)
	return {"b_levels": seen.size(), "codes": codes.size(), "amax": amax}


func _street_sprite() -> Sprite2D:
	for ch in battle.city.get_children():
		if ch is Sprite2D and ch != battle.city.paths_node and (ch as Sprite2D).texture != null:
			return ch
	return null


func _run() -> void:
	# the arrays themselves
	var a8: Texture2DArray = Ground2.tile_array("grass")
	_check(a8.get_layers() == 8 and a8.get_width() == 512 and a8.get_height() == 512, "Ground2.tile_array: 8 layers of 512 px (%d x %d x %d)" % [a8.get_layers(), a8.get_width(), a8.get_height()])
	var a5: Texture2DArray = TerrainLayer._tile_array("grass")
	_check(a5.get_layers() == 5 and a5.get_width() == 256, "the old array: 5 layers of 256 px")

	# a West town, switch on
	await _open("west_town", "3d", 1)
	var m: ShaderMaterial = battle.view3d.terrain_mat
	var ta = m.get_shader_parameter("tile_array")
	_check(ta is Texture2DArray and ta.get_layers() == 8 and ta.get_width() == 512, "on: the board's tile array is 8 x 512 px")
	_check(m.get_shader_parameter("ground2") == true, "on: ground2 is set")
	_check(m.get_shader_parameter("g2_streets") == true, "on: the street texture is the soft one")
	var pz = m.get_shader_parameter("plaza_m")
	_check(pz is Vector3 and pz.z > 0.0, "on: a town with a plaza sets plaza_m (%s)" % str(pz))
	var sp := _street_sprite()
	_check(sp != null and sp.has_meta("g2"), "on: the street sprite carries the ground pass's meta")
	var lr := _levels(sp.texture, 0)
	var lg := _levels(sp.texture, 1)
	var la := _levels(sp.texture, 3)
	_check(lr > 16 and lg > 16, "on: soft fields (distinct levels R %d, G %d, A %d)" % [lr, lg, la])
	var ur := false
	var dflt = RenderingServer.shader_get_parameter_default(m.shader.get_rid(), "crown_discs")
	for u in m.shader.get_shader_uniform_list():
		if str(u["name"]) == "crown_discs":
			ur = true
	_check(ur and is_equal_approx(float(dflt), 1.0), "crown_discs exists and defaults to 1.0 (%s)" % str(dflt))
	m.set_shader_parameter("crown_discs", 0.0)
	_check(is_equal_approx(float(m.get_shader_parameter("crown_discs")), 0.0), "crown_discs can be set to 0.0")
	if battle.tracks != null and battle.tracks.vp != null:
		var mi: Image = battle.tracks.vp.get_texture().get_image()
		var c0 := mi.get_pixel(3, 3)
		_check(c0.r + c0.g + c0.b < 0.01, "on: the tracks target starts black (%s)" % str(c0))

	var vs := _veg_stats(m)
	_check(int(vs["b_levels"]) > 16, "fields on: the vegmap's B is a distance field (%d levels)" % int(vs["b_levels"]))
	_check(int(vs["codes"]) > 0 and int(vs["amax"]) <= 248, "fields on: A holds field codes 1 .. 248 (%d distinct, max %d)" % [int(vs["codes"]), int(vs["amax"])])
	_check(m.get_shader_parameter("g2_fa") == true, "fields on: g2_fa is set")
	_check(battle.terrain.field_cells > 0, "fields on: the terrain layer counted its field cells (%d)" % battle.terrain.field_cells)
	_check(battle.view3d._gc_node != null and battle.view3d._gc_node.g2, "fields on: the ground canvas leaves the field decals out")
	for cd in [FieldSdf.code(0, 0, 0), FieldSdf.code(1, 3, 30), FieldSdf.code(0, 2, 15)]:
		_check(cd >= 1 and cd <= 248, "field code %d in range" % cd)
	_check(is_equal_approx(FieldSdf.code_rot(FieldSdf.code(0, 1, 15)), 0.0) and is_equal_approx(FieldSdf.code_rot(FieldSdf.code(1, 1, 30)), 0.15 + PI * 0.5),
		"the code's rows turn decodes (%f, %f)" % [FieldSdf.code_rot(FieldSdf.code(0, 1, 15)), FieldSdf.code_rot(FieldSdf.code(1, 1, 30))])

	# a West fort: the ring's parade ground fills the street texture's B
	await _open("west_fort_storm", "3d", 1)
	sp = _street_sprite()
	var lb := _levels(sp.texture, 2) if sp != null else 0
	_check(sp != null and lb > 16, "fort on: the parade ground is a soft field in B (%d levels)" % lb)
	await _open("west_fort_storm", "3d", 0)
	sp = _street_sprite()
	_check(sp != null and not sp.has_meta("g2"), "fort off: the old street texture (colours, no parade field)")

	# the same town, switch off
	await _open("west_town", "3d", 0)
	m = battle.view3d.terrain_mat
	ta = m.get_shader_parameter("tile_array")
	_check(ta is Texture2DArray and ta.get_layers() == 5 and ta.get_width() == 256, "off: the old 5 x 256 array")
	_check(m.get_shader_parameter("ground2") != true and m.get_shader_parameter("g2_streets") != true, "off: neither ground2 nor g2_streets")
	pz = m.get_shader_parameter("plaza_m")
	_check(pz == null or (pz is Vector3 and pz.z == 0.0), "off: plaza_m unset")
	sp = _street_sprite()
	_check(sp != null and not sp.has_meta("g2"), "off: the old street texture (no ground pass meta)")
	vs = _veg_stats(m)
	_check(int(vs["b_levels"]) == 0 and int(vs["codes"]) <= 2 and m.get_shader_parameter("g2_fa") != true and battle.terrain.field_cells == 0,
		"fields off: the vegmap's B is the old 0 / 255 mask (%d levels), no g2_fa, no field cells" % int(vs["b_levels"]))
	_check(not battle.view3d._gc_node.g2, "fields off: the ground canvas keeps the field decals")
	if battle.tracks != null and battle.tracks.vp != null:
		var mi2: Image = battle.tracks.vp.get_texture().get_image()
		var c1 := mi2.get_pixel(3, 3)
		_check(c1.r + c1.g + c1.b > 0.05, "off: the tracks target keeps the project's clear colour (%s)" % str(c1))

	# a field map: no town, no street texture, no plaza
	await _open("battle_2000", "3d", 1, true)
	m = battle.view3d.terrain_mat
	_check(m.get_shader_parameter("g2_streets") != true, "field: no street uniforms")
	pz = m.get_shader_parameter("plaza_m")
	_check(pz == null or (pz is Vector3 and pz.z == 0.0), "field: no plaza")
	_check(battle.terrain.field_cells == 0 and m.get_shader_parameter("g2_fa") == true, "field: a map without fields sets no field cells (g2_fa on)")

	# the flat views never switch it on (Ground2.enabled() follows the view)
	Ground2.force = -1
	BoardView.v3d = false
	_check(not Ground2.enabled(), "the flat views: Ground2.enabled() is false")
	for view in ["top", "oblique"]:
		await _open("west_town", view, -1)
		m = battle.terrain.material_ref
		ta = m.get_shader_parameter("tile_array")
		_check(ta is Texture2DArray and ta.get_layers() == 5 and m.get_shader_parameter("ground2") != true, "%s view: the old array, ground2 unset" % view)
	Ground2.force = -1
	print("RESULT: PASS" if ok else "RESULT: FAIL")
	quit(0 if ok else 1)
