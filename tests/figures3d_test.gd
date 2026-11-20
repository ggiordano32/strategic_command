extends SceneTree
## The 3D figures (docs/design/art_pipeline.md "3D figures: the pilot"; needs a window, the texture path at High):
##   godot --path . --resolution 1280x720 -s tests/figures3d_test.gd -- --soldiers=gpu --quality=high
## 1. the pack: the unit's meshes (near / far triangle counts), the bone texture RGBAH, the action table.
## 2. a real 3D battle (lancers, Spanish pikemen, musketeers, buccaneers) with the figures forced on: the musketeers' men are MultiMesh
##    instances (as many as the unit's soldiers) and no card of theirs is drawn (the cards' pass hidden for their sets: with the figures'
##    instances hidden the unit's pixels are gone); every other unit still draws cards.
## 3. the pick: the card shader and the figure shader both compiled with PICK_DEBUG (action and frame as colour), the musketeers in each state
##    (standing, kneeling, walking, fighting, shooting, falling, lying): the figures show the cards' actions and frames.
## 4. size: a lone musketeer's pixel height as a card and as a figure, within 5 %.
## 5. LOD: the far figure at a far zoom (100 triangles a man), the near one at a near zoom.
## 6. the switch off: no figures, no MultiMesh of them, the cards' set not hidden.
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const SpriteOb := preload("res://game/sprite_ob.gd")
const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const SideView := preload("res://game/side_view.gd")
const Quality := preload("res://game/quality.gd")
const Figures3D := preload("res://game/figures3d.gd")
## Triangle bounds by unit key: [hero min, hero max, mid min, mid max, far max]; a unit without a line here takes the kit's.
const TRI_DEFAULT := [600, 1400, 300, 700, 210]   # (a lightly clad figure needs fewer)
const TRI_MOUNTED := [1500, 2600, 800, 1400, 340]   # (a horse and its rider)
const TRI_BOUNDS := {"lancers": TRI_MOUNTED, "pistoleers": TRI_MOUNTED, "dragoons": TRI_MOUNTED, "mounted_arquebusiers": TRI_MOUNTED, "shock_cavalry": TRI_MOUNTED, "equites": TRI_MOUNTED,
	"cannon": [400, 1200, 200, 700, 200], "mortar": [150, 600, 100, 400, 120], "naval_gun": [300, 900, 150, 500, 220],
	"legionaries": [600, 1400, 300, 700, 210], "triarii": [600, 1400, 300, 700, 210]}   # (the guns: engines' figures)

var b
var _ok := true
var _dbg: Dictionary = {}


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _tick(n: int) -> void:
	b.sim.tick += n
	b._acc = 0.0
	b.soldiers.upload()
	await _f(3)


func _shot() -> Image:
	return root.get_texture().get_image()


func _debug_shader(sh: Shader, anchor: String) -> Shader:
	var key := str(sh.resource_path)
	if not _dbg.has(key):
		var d := Shader.new()
		d.code = sh.code.replace(anchor, "#define PICK_DEBUG\n" + anchor)
		_dbg[key] = d
	return _dbg[key]


## The picks on screen {"act:frame": pixels}: the holders of a real share.
func _picks(img: Image) -> Dictionary:
	var d := {}
	for y in img.get_height():
		for x in range(500, 780):
			var c := img.get_pixel(x, y)
			if c.b < 0.97 or c.r > 0.75:
				continue
			var k := "%d:%d" % [int(floor(c.r * 16.0)), int(floor(c.g * 16.0))]
			d[k] = int(d.get(k, 0)) + 1
	var tot := 0
	for k in d:
		tot += d[k]
	var out := {}
	for k in d:
		if d[k] * 40 >= tot:
			out[k] = d[k]
	return out


func _acts(p: Dictionary) -> Array:
	var a := {}
	for k in p:
		a[int(str(k).get_slice(":", 0))] = true
	var l := a.keys()
	l.sort()
	return l


func _major_in(a: Dictionary, o: Dictionary) -> bool:
	var tot := 0
	for k in a:
		tot += a[k]
	for k in a:
		if a[k] * 10 >= tot and not o.has(k):
			return false
	return true


## The triangles a pass draws with every unit of the battle at detail `t`.
func _tris_want(v, t: int) -> int:
	var n := 0
	for key in v.figures.counts:
		n += int(v.figures.counts[key]) * int((Figures3D.info(key)["tris"] as Array)[t])
	return n


func _setup(model: bool, one := false) -> void:
	if b != null:
		b.queue_free()
		await _f(3)
	Figures3D.force_on = model
	Figures3D.force_off = not model
	SpriteOb.forced = 1
	SpriteOb.disable_anim()
	var tys := [UT.index_of("lancers"), UT.index_of("w_pikemen"), UT.index_of("musketeers"), UT.index_of("buccaneers")]
	var units: Array = []
	for c in 4:
		units.append(Scenarios.unit(0, tys[c], 1 if (one and c == 2) else 12, 24 + c * 12, 24, Scenarios.FACE_DOWN, 1 if (one and c == 2) else 6))
	b = Battle.new()
	b.custom_scenario = {"width_m": 80, "height_m": 60, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _f(40)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	b.sim.sup_on = 1
	b.sim.prev_x = b.sim.pos_x.duplicate()
	b.sim.prev_y = b.sim.pos_y.duplicate()
	for u in b.sim.n_units:
		b.sim.u_ftarget[u] = -1
	b.soldiers.upload()
	b._fit_camera()
	b.camera.zoom = Vector2(4.0, 4.0)
	b.sim.tick = 1000
	var v = b.view3d
	v.men_mat.shader = _debug_shader(v.men_mat.shader, "#include")
	if v.figures != null:
		for k in v.figures.mats:
			(v.figures.mats[k] as ShaderMaterial).shader = _debug_shader(Figures3D.SHADER, "#define V3D")
	await _tick(20)


func _look(u: int) -> void:
	b._cam_to(Vector2(b.sim.u_cx[u], b.sim.u_cy[u]) / 1024.0 * Battle.PX_PER_M)


func _states() -> Dictionary:
	var res := {}
	var snap := func(name: String) -> void:
		_look(2)
		await _f(2)
		res[name] = _picks(_shot())
	await _f(2)
	await snap.call("standing")
	for u in b.sim.n_units:
		b.sim.u_sus[u] = 1
	await _tick(1)
	await _tick(8)
	await snap.call("kneel")
	for u in b.sim.n_units:
		b.sim.u_sus[u] = 0
	await _tick(2)
	for i in b.sim.n:
		b.sim.prev_x[i] = b.sim.pos_x[i] - 60
	await _tick(1)
	await snap.call("walk")
	b.sim.prev_x = b.sim.pos_x.duplicate()
	await _tick(2)
	for i in b.sim.n:
		if b.sim.state[i] == 0:
			b.sim.state[i] = 1
	await _tick(2)
	await snap.call("fighting")
	for i in b.sim.n:
		if b.sim.state[i] == 1:
			b.sim.state[i] = 0
	for u in b.sim.n_units:
		b.sim.u_ftarget[u] = 0
	await _tick(2)
	await snap.call("shooting")
	for u in b.sim.n_units:
		b.sim.u_ftarget[u] = -1
	await _tick(2)
	for u in b.sim.n_units:
		var base: int = b.sim.u_slot_base[u]
		var killed := 0
		for s in b.sim.u_alive[u]:
			if s % 3 == 0:
				b.sim.state[b.sim.slot_soldier[base + s]] = 4
				killed += 1
		b.sim.u_alive[u] -= killed
	await _tick(1)
	await snap.call("fall0")
	await _tick(3)
	await snap.call("fall3")
	await _tick(12)
	await snap.call("lying")
	return res


## The pixel height of the picks (blue-marked pixels) in the middle of the screen.
func _height(img: Image) -> int:
	var y0 := 99999
	var y1 := -1
	for y in img.get_height():
		for x in range(400, 880):
			var c := img.get_pixel(x, y)
			if c.b >= 0.97 and c.r <= 0.75:
				y0 = mini(y0, y)
				y1 = maxi(y1, y)
	return y1 - y0 + 1 if y1 >= 0 else 0


func _hide_bit(hv, s: int) -> bool:
	return hv != null and s < 96 and ((hv[s / 24] >> (s % 24)) & 1) != 0


## The hidden sets are exactly the base and twin of the pack's units present in the battle (men's and ghost's pass alike).
func _hidden_ok(v) -> bool:
	var ids := []
	for k in v.figures.sets:
		for sid in v.figures.sets[k]:
			if int(sid) > 0:      # (a unit with no melee twin holds 0 or -1 there: no set)
				ids.append(int(sid))
	var ok: bool = not ids.is_empty()
	for k in Figures3D.unit_keys():
		var info: Dictionary = Figures3D.info(k)
		var base: int = SpriteAtlas.SETS.find(k) + 1
		var present := false
		for q in b.sim.n_units:
			present = present or (b.soldiers._unit_look[q] & 63) == base
		if present:
			ok = ok and v.figures.sets.has(k) and _hide_bit(v.men_mat.get_shader_parameter("fig_hide"), base)
			if str(info.get("bay", "")) != "":
				ok = ok and _hide_bit(v.men_mat.get_shader_parameter("fig_hide"), SideView.set_id(str(info["bay"])))
	for s in range(0, 96):
		ok = ok and (_hide_bit(v.men_mat.get_shader_parameter("fig_hide"), s) == (s in ids)) and (v.ghost_mat == null or _hide_bit(v.ghost_mat.get_shader_parameter("fig_hide"), s) == (s in ids))
	return ok


func _run() -> void:
	UiScale._dpr_override = 1.0
	UiScale._touch_override = 0
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	# 1. the pack
	_check(Figures3D.pack_ok() and "musketeers" in Figures3D.unit_keys(), "the pack has the musketeers")
	var inf: Dictionary = Figures3D.info("musketeers")
	_check(int(inf.get("kind", -1)) == 1, "the musketeers' kind in the pack is 1 (a musket)")
	for pk in Figures3D.unit_keys():
		var pi: Dictionary = Figures3D.info(pk)
		var bd: Array = TRI_BOUNDS.get(pk, TRI_DEFAULT)   # [hero min, hero max, mid min, mid max, far max]
		var trs: Array = pi.get("tris", [0, 0])
		_check(trs.size() == 3 and int(trs[0]) >= bd[0] and int(trs[0]) <= bd[1] and int(trs[1]) >= bd[2] and int(trs[1]) <= bd[3] and int(trs[2]) <= bd[4], "%s triangles: hero %d (%d to %d), mid %d (%d to %d), far %d (at most %d)" % [pk, trs[0], bd[0], bd[1], trs[1], bd[2], bd[3], trs[2], bd[4]])
		var ptex: ImageTexture = pi["tex"]
		_check(ptex.get_image().get_format() == Image.FORMAT_RGBAH, "%s: the bone texture is RGBAH %s" % [pk, str(ptex.get_size())])
	var af: PackedFloat32Array = inf["acts"]
	_check(af[1 * 4 + 1] == 6.0 and af[6 * 4 + 1] == 8.0 and af[(12 + 8) * 4 + 1] == 4.0 and af[(12 + 6) * 4 + 1] == 0.0, "the action table: walk 6, rest 8, the bayonet twin's attack2 4 and no rest")
	# 2. figures on: instances, cards hidden
	await _setup(true)
	var v = b.view3d
	_check(v.figures != null, "with the switch on the view has figures")
	var want := 0
	for i in b.sim.n:
		if (b.soldiers._unit_look[b.sim.unit_of[i]] & 63) == 16:
			want += 1
	var mm: MultiMesh = (v.figures.mmis["musketeers"][0] as MultiMeshInstance3D).multimesh
	var all_want := 0     # (the men of every pack unit in the battle: the pikemen beside them are figures too)
	for i in b.sim.n:
		var sid: int = b.soldiers._unit_look[b.sim.unit_of[i]] & 63
		for pk in Figures3D.unit_keys():
			if sid == SpriteAtlas.SETS.find(pk) + 1:
				all_want += 1
	_check(v.figures.men == all_want and mm.instance_count == want and want == 12, "the musketeers are %d MultiMesh instances (%d soldiers; %d figures in all)" % [mm.instance_count, want, v.figures.men])
	_check(_hidden_ok(v), "the base and twin set of every pack unit in the battle are hidden in the men's pass and the ghost's (and no other)")
	_check(_hide_bit(v.men_mat.get_shader_parameter("fig_hide"), 16), "the cards of the musketeers' sets are hidden in the men's pass")
	_look(2)
	for k in v.figures.mmis:
		for mi in v.figures.mmis[k]:
			(mi as MultiMeshInstance3D).visible = false
	await _f(3)
	var hidden: Dictionary = _picks(_shot())
	_check(hidden.is_empty(), "no card of the musketeers draws (%s)" % str(hidden))
	v.figures.set_zoom(v.cam_size, 720.0)
	for k in v.figures.mmis:
		(v.figures.mmis[k][v.figures.tier] as MultiMeshInstance3D).visible = true
	await _f(3)
	var shown: Dictionary = _picks(_shot())
	_check(not shown.is_empty(), "the figures draw there (%d picks)" % shown.size())
	for u in [0, 1, 3]:
		_look(u)
		await _f(2)
		var im := _shot()
		var n := 0
		for y in range(0, im.get_height(), 2):
			for x in range(500, 780, 2):
				var c := im.get_pixel(x, y)
				if c.b >= 0.97 and c.r <= 0.75:
					n += 1
		_check(n > 50, "unit %d (%s) still draws cards (%d pixels)" % [u, UT.key_of(b.sim.u_otype[u]), n])
	# 3. the picks
	var fig: Dictionary = await _states()
	await _setup(false)
	var spr: Dictionary = await _states()
	var same := true
	for st in spr:
		var a: Array = _acts(spr[st])
		var o: Array = _acts(fig[st])
		if a != o or not _major_in(spr[st], fig[st]) or not _major_in(fig[st], spr[st]):
			same = false
			print("  differ at ", st, ": cards ", spr[st], " figures ", fig[st])
	_check(same, "the figures pick the cards' actions and frames in every state")
	# 4. size
	await _setup(false, true)
	b.camera.zoom = Vector2(4.0, 4.0)
	_look(2)
	await _tick(2)
	var hs := _height(_shot())
	await _setup(true, true)
	b.camera.zoom = Vector2(4.0, 4.0)
	_look(2)
	await _tick(2)
	var hf := _height(_shot())
	_check(hs > 40 and hf > 0 and absf(float(hf - hs)) / float(hs) <= 0.05, "a lone musketeer is %d px tall as a card, %d px as a figure (within 5 %%)" % [hs, hf])
	# 5. LOD
	await _setup(true)
	v = b.view3d
	v.figures.set_zoom(300.0, 720.0)   # (checked at once: the view's own sync_camera sets the real zoom every frame)
	_check(v.figures.far and (v.figures.mmis["musketeers"][2] as MultiMeshInstance3D).visible and not (v.figures.mmis["musketeers"][0] as MultiMeshInstance3D).visible, "far zoom: the far figure")
	_check(v.figures.tris_drawn() == _tris_want(v, 2), "far: %d triangles drawn" % v.figures.tris_drawn())
	v.figures.set_zoom(36.0, 720.0)    # (a man 30 px tall: the game's normal zoom)
	_check(v.figures.tier == 1 and (v.figures.mmis["musketeers"][1] as MultiMeshInstance3D).visible and v.figures.tris_drawn() == _tris_want(v, 1), "normal zoom: the mid figure (%d triangles)" % v.figures.tris_drawn())
	v.figures.set_zoom(12.0, 720.0)
	_check(v.figures.tier == 0 and (v.figures.mmis["musketeers"][0] as MultiMeshInstance3D).visible, "near zoom: the hero figure (%d triangles for 12 men)" % v.figures.tris_drawn())
	# the tier cap
	Figures3D.force_tier = 1
	await _setup(true)
	v = b.view3d
	v.figures.set_zoom(12.0, 720.0)
	_check(v.figures.tier == 1 and (v.figures.mmis["musketeers"][1] as MultiMeshInstance3D).visible and not (v.figures.mmis["musketeers"][0] as MultiMeshInstance3D).visible, "cap 1 at a near zoom: the mid figure, not the hero")
	_check(Figures3D.max_tier_cap(3) == 1 and Figures3D.max_tier_cap(2) == 1, "the cap is clamped to the pack's tiers")
	Figures3D.force_tier = 2
	v.figures.set_zoom(36.0, 720.0)
	_check(v.figures.tier == 2 and Figures3D.max_tier_cap(3) == 2, "cap 2: the far figure at the normal zoom")
	Figures3D.force_tier = -1
	_check(Figures3D.max_tier_cap(3) == (1 if Quality.is_low() else 0), "no cap given: Low drops the hero, High keeps it")
	# the hide mask: any set id up to 95, many at once
	var hv := Figures3D.hide_value([1, 16, 23, 24, 52, 64, 95, 96, 0])
	var hit := true
	for s in range(0, 100):
		hit = hit and (_hide_bit(hv, s) == (s in [1, 16, 23, 24, 52, 64, 95]))
	_check(hit and Figures3D.hide_value([]) == Vector4i.ZERO, "hide mask: sets 1, 16, 23, 24, 52, 64, 95 set (6+ at once, above 63 too), others (0, 96) not")
	# drop clears the hide
	var dv = b.view3d
	dv.figures.drop()
	_check(dv.men_mat.get_shader_parameter("fig_hide") == Vector4i.ZERO, "after drop nothing is hidden")
	# 6. off
	await _setup(false)
	var fh = b.view3d.men_mat.get_shader_parameter("fig_hide")
	_check(b.view3d.figures == null and (fh == null or fh == Vector4i.ZERO), "switch off: no figures, no card hidden")
	var mmn := 0
	for ch in b.view3d.get_children():
		if ch.get_script() != null and str(ch.get_script().resource_path).ends_with("figures3d.gd"):
			mmn += 1
	_check(mmn == 0, "switch off: no figures node in the view")
	Figures3D.force_on = false
	Figures3D.force_off = false
	SpriteOb.forced = -1
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)
