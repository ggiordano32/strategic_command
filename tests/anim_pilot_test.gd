extends SceneTree
## The animation set (docs/design/art_pipeline.md "The animation pilot"; needs a window and the GPU path at High):
##   godot --path . --resolution 1280x720 -s tests/anim_pilot_test.gd -- --soldiers=gpu --quality=high
## 1. the tables: the base manifest holds today's six actions on two pages, the animation pages (assets/sprites_anim) rest / crouch /
##    attack2 / fall for every foot set and gallop for every mounted set, each page within 4096; SpriteOb.enable_anim / disable_anim
##    put the counts in `cells2` and take them out; want_anim by Graphics setting, path and flag.
## 2. the pick: a real 3D battle (a mounted unit, the Roman principes, musketeers, archers), the men's shader compiled with PICK_DEBUG (each
##    card painted with its action and frame), in every state, on four configurations: GPU path with the set on (the default),
##    the CPU path (the set dropped), the CPU path with --anim-pilot=1 forced (the same picks as the GPU path), the GPU path with
##    --anim-pilot=0 (today's frames).
## 3. the state word: a body lying long carries no fall age.
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const SpriteOb := preload("res://game/sprite_ob.gd")
const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const SoldierLayer := preload("res://game/soldier_layer.gd")
const Quality := preload("res://game/quality.gd")

var b
var _ok := true
var _dbg: Dictionary = {}    # path -> debug Shader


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


func _set_of(key: String) -> int:
	return SpriteAtlas.SETS.find(key) + 1


## cells2 of a set: [rest, crouch, attack2, fall, kind]
func _c2(si: int) -> Array:
	var p := int(SpriteOb.cells2[si >> 2][si & 3])
	return [p & 15, (p >> 4) & 15, (p >> 8) & 15, (p >> 12) & 15, (p >> 16) & 15, (p >> 20) & 15]


func _counts(si: int) -> Array:
	var p := int(SpriteOb.cells[si].w)
	return [p & 15, (p >> 4) & 15, (p >> 8) & 15, (p >> 12) & 15, (p >> 16) & 15, (p >> 20) & 15]


func _tables() -> void:
	SpriteOb.forced = -1
	_check(SpriteOb.ensure() and SpriteOb.source == "sprites_ob", "the oblique sheets load")
	SpriteOb.disable_anim()
	_check(SpriteOb.ACTIONS.size() == 11 and SpriteOb.tab.get_width() == 11 * 8 * SpriteOb.max_frames * 2, "11 actions in the table (width %d, max frames %d)" % [SpriteOb.tab.get_width(), SpriteOb.max_frames])
	var base: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites_ob/manifest.json"))
	var pages: Array = base["atlas"]["pages"]
	var ok := pages.size() == 2
	for p in pages:
		ok = ok and int(p["size"][0]) <= 4096 and int(p["size"][1]) <= 4096
	_check(ok, "two base pages within 4096 (%s)" % str(pages.map(func(p): return p["size"])))
	_check((base["atlas"]["actions"] as Array) == ["idle", "walk", "attack", "death", "sidestep", "backstep"], "the base manifest holds today's six actions")
	var anim: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites_anim/manifest.json"))
	var apages: Array = anim["atlas"]["pages"]
	ok = apages.size() >= 1 and apages.size() <= 2
	for p in apages:
		ok = ok and int(p["size"][0]) <= 4096 and int(p["size"][1]) <= 4096
	_check(ok, "the animation pages within 4096 (%s)" % str(apages.map(func(p): return p["size"])))
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/sprites/spec.json"))
	var want_foot := 0
	var want_mount := 0
	for si in SpriteAtlas.SETS.size():
		var key: String = SpriteAtlas.SETS[si]
		for a in ["rest", "crouch", "attack2", "fall", "gallop"]:
			var us: Array = spec["actions"][a]["units"]
			if key in us:
				if a == "gallop":
					want_mount += 1
				elif a == "rest":
					want_foot += 1
	_check(want_foot >= 34 and want_mount >= 9, "the spec lists %d foot sets and %d mounted sets with the animation actions" % [want_foot, want_mount])
	_check(_c2(_set_of("legionaries")).slice(0, 5) == [0, 0, 0, 0, 0], "before enable_anim the counts are zero")
	_check(SpriteOb.want_anim(true, false) and not SpriteOb.want_anim(true, true) and not SpriteOb.want_anim(false, false), "want_anim: on at High on the GPU path, off at Low and on the CPU path")
	SpriteOb.forced = 1
	_check(SpriteOb.want_anim(false, true), "--anim-pilot=1 forces it on")
	SpriteOb.forced = 0
	_check(not SpriteOb.want_anim(true, false), "--anim-pilot=0 forces it off")
	SpriteOb.forced = -1
	_check(SpriteOb.enable_anim() and SpriteOb.anim, "enable_anim loads the extra pages (%d, %.1f MB)" % [SpriteOb.anim_pages, SpriteOb.anim_bytes / 1048576.0])
	var bad := 0
	var feet := 0
	var mounts := 0
	for si in SpriteAtlas.SETS.size():
		var key: String = SpriteAtlas.SETS[si]
		var got := _c2(si + 1)
		var want := []
		for a in ["rest", "crouch", "attack2", "fall", "gallop"]:
			var us: Array = spec["actions"][a]["units"]
			want.append(int(spec["actions"][a]["frames"]) if key in us else 0)
		if got.slice(0, 5) != want:
			bad += 1
			print("  counts of ", key, " ", got, " want ", want)
		if want[0] > 0:
			feet += 1
		if want[4] > 0:
			mounts += 1
	_check(bad == 0 and feet >= 34 and mounts >= 9, "every foot set (%d) has rest 8, crouch 4, attack2 4, fall 6 and every mounted set (%d) gallop 6, nothing else does" % [feet, mounts])
	_check(_c2(_set_of("musketeers"))[5] == 1 and _c2(_set_of("archers"))[5] == 2 and _c2(_set_of("legionaries"))[5] == 0, "kinds: musket 1, bow 2, melee 0")
	_check(_counts(_set_of("heavy_swords")).slice(0, 4) == [1, 6, 4, 3] and _counts(_set_of("shock_cavalry")).slice(0, 2) == [1, 6], "the six old counts are unchanged with the set on")
	_check(SpriteOb.shade2 != null and SpriteOb.split2 == SpriteOb.split + SpriteOb.sheet1.y, "the extra pages stack after the base pages")
	SpriteOb.disable_anim()
	_check(not SpriteOb.anim and _c2(_set_of("legionaries")).slice(0, 5) == [0, 0, 0, 0, 0] and SpriteOb.shade2 == null, "disable_anim: counts zero, extra pages freed")


## The card colours of the men inside x range: {"act:fr": count}
func _picks(img: Image, x0: int, x1: int) -> Dictionary:
	var d := {}
	for y in range(0, img.get_height(), 1):
		for x in range(x0, x1, 1):
			var c := img.get_pixel(x, y)
			if c.b < 0.97 or c.r > 0.75:
				continue
			var lr := c.r
			var lg := c.g
			var act := int(floor(lr * 16.0))
			var fr := int(floor(lg * 16.0))
			var k := "%d:%d" % [act, fr]
			d[k] = int(d.get(k, 0)) + 1
	# (anti-aliased edges give odd pairs: keep the ones with a real share)
	var tot := 0
	for k in d:
		tot += d[k]
	var out := {}
	for k in d:
		if d[k] * 40 >= tot:
			out[k] = d[k]
	return out


func _lin(v: float) -> float:
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)


func _acts(p: Dictionary) -> Array:
	var a := {}
	for k in p:
		a[int(str(k).get_slice(":", 0))] = true
	var l := a.keys()
	l.sort()
	return l


func _frs(p: Dictionary, act: int) -> Array:
	var a := {}
	for k in p:
		if int(str(k).get_slice(":", 0)) == act:
			a[int(str(k).get_slice(":", 1))] = true
	var l := a.keys()
	l.sort()
	return l


func _tick(n: int) -> void:
	b.sim.tick += n
	b._acc = 0.0   # (the battle sets the interpolation from this every frame: 0, the clock now = tick - 1)
	b.soldiers.upload()
	await _f(3)


func _shot() -> Image:
	return root.get_texture().get_image()


## cfg: "gpu" (the default: the set on at High on the GPU path), "cpu" (the compatible path: the set dropped), "cpu_on"
## (--anim-pilot=1 on the compatible path), "gpu_off" (--anim-pilot=0).
func _setup(cfg: String) -> void:
	if b != null:
		b.queue_free()
		await _f(3)
	SpriteOb.forced = 1 if cfg == "cpu_on" else (0 if cfg == "gpu_off" else -1)
	SpriteOb.disable_anim()
	var tys := [UT.index_of("cav"), UT.index_of("principes"), UT.index_of("musketeers"), UT.index_of("archer")]
	var units: Array = []
	for c in 4:
		units.append(Scenarios.unit(0, tys[c], 12, 24 + c * 12, 24, Scenarios.FACE_DOWN, 6))
	b = Battle.new()
	b.custom_scenario = {"width_m": 80, "height_m": 60, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _f(40)   # (the view builds twice: the first men on the coarse grid, the next once the lift field is there; then the probe)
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
	b._zoom_at(b.get_viewport_rect().size * 0.5, 5.0 / b.camera.zoom.x)
	if cfg == "cpu" or cfg == "cpu_on":
		b.view3d._use_compatible()
	var want_on := cfg == "gpu" or cfg == "cpu_on"
	_check(b.view3d.path_name() == ("cpu" if cfg.begins_with("cpu") else "gpu") and SpriteOb.anim == want_on, "%s: path %s, the animation set %s (fine %s, low %s, forced path '%s')" % [cfg, b.view3d.path_name(), "on" if SpriteOb.anim else "off", str(BoardView.fine), str(Quality.is_low()), SoldierLayer.forced_path()])
	var key := str(b.view3d.men_mat.shader.resource_path)
	if not _dbg.has(key):
		var sh := Shader.new()
		sh.code = (b.view3d.men_mat.shader as Shader).code.replace("#include", "#define PICK_DEBUG\n#include")
		_dbg[key] = sh
	b.view3d.men_mat.shader = _dbg[key]
	b.sim.tick = 1000
	b.soldiers.upload()
	await _tick(20)


func _state_all(st: int) -> void:
	for i in b.sim.n:
		if b.sim.state[i] == 0 or b.sim.state[i] == 1:
			b.sim.state[i] = st


## Runs the states on one configuration; returns {state: [pick dict per unit]}.
func _pass(cfg: String) -> Dictionary:
	await _setup(cfg)
	var res := {}
	var snap := func(name: String) -> void:
		var per: Array = []
		for u in 4:
			b._cam_to(Vector2(b.sim.u_cx[u], b.sim.u_cy[u]) / 1024.0 * Battle.PX_PER_M)
			await _f(2)
			per.append(_picks(_shot(), 510, 770))
		res[name] = per
	await _f(2)
	await snap.call("standing")
	for u in b.sim.n_units:
		b.sim.u_sus[u] = 1 if u % 2 == 0 else 2
	await _tick(1)
	await snap.call("down0")
	await _tick(8)
	await snap.call("kneel")
	for u in b.sim.n_units:
		b.sim.u_sus[u] = 0
	await _tick(2)
	# a run: every unit running and its men moving (the gallop is the mounted unit's, the others walk)
	for i in b.sim.n:
		b.sim.prev_x[i] = b.sim.pos_x[i] - 60
	for u in b.sim.n_units:
		b.sim.u_run[u] = 1
	await _tick(1)
	await snap.call("run")
	for u in b.sim.n_units:
		b.sim.u_run[u] = 0
	b.sim.prev_x = b.sim.pos_x.duplicate()
	await _tick(2)
	_state_all(1)
	await _tick(2)
	await snap.call("fighting")
	_state_all(0)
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


## Every pick that holds 10 % of a's pixels is in b (the men's overlaps differ by a pixel between the paths' ground lifts).
func _major_in(a: Dictionary, b2: Dictionary) -> bool:
	var tot := 0
	for k in a:
		tot += a[k]
	for k in a:
		if a[k] * 10 >= tot and not b2.has(k):
			return false
	return true


func _expect_old(r: Dictionary, label: String) -> void:
	# today's frames: columns 0 mounted cavalry, 1 legionaries, 2 musketeers, 3 archers
	for c in 4:
		_check(_acts(r["standing"][c]) == [0], "%s: unit %d stands on idle %s" % [label, c, str(_acts(r["standing"][c]))])
		_check(_acts(r["kneel"][c]) == [0], "%s: unit %d kneels as the squashed idle card" % [label, c])
		_check(_acts(r["run"][c]) == [1], "%s: unit %d runs on the walk frames %s" % [label, c, str(_acts(r["run"][c]))])
		_check(_acts(r["fighting"][c]) == [2], "%s: one attack in a melee (unit %d)" % [label, c])
		for st in ["fall0", "fall3", "lying"]:
			_check(not _acts(r[st][c]).has(9) and _frs(r[st][c], 3) == [2], "%s: the dead lie on the death's last frame at once (unit %d, %s)" % [label, c, st])


func _expect_on(r: Dictionary, label: String) -> void:
	_check(_acts(r["standing"][0]) == [0], "%s: the cavalry stand on idle (no rest frames)" % label)
	_check(_acts(r["run"][0]) == [10] and _frs(r["run"][0], 10).size() >= 3, "%s: the cavalry gallop, each man on his own frame %s" % [label, str(_frs(r["run"][0], 10))])
	_check(_acts(r["fighting"][0]) == [2] and _acts(r["kneel"][0]) == [0], "%s: the cavalry keep one attack and the squash" % label)
	_check(not _acts(r["fall0"][0]).has(9) and _frs(r["fall0"][0], 3) == [0] and _frs(r["fall3"][0], 3) == [1] and _frs(r["lying"][0], 3) == [2], "%s: the cavalry's dead play the 3 death frames through (%s, %s, lying %s)" % [label, str(_frs(r["fall0"][0], 3)), str(_frs(r["fall3"][0], 3)), str(_frs(r["lying"][0], 3))])
	for c in [1, 2, 3]:
		_check(_acts(r["standing"][c]) == [6] and _frs(r["standing"][c], 6).size() >= 3, "%s: unit %d rests, each man on his own frame %s" % [label, c, str(_frs(r["standing"][c], 6))])
		var kn: Array = _acts(r["kneel"][c])
		_check(kn == [7] and _frs(r["kneel"][c], 7).filter(func(fr): return fr >= 2).size() == _frs(r["kneel"][c], 7).size(), "%s: unit %d holds the kneel (crouch frames 2-3: %s)" % [label, c, str(_frs(r["kneel"][c], 7))])
		var d0: Array = _acts(r["down0"][c])
		_check(d0.has(6) or (d0.has(7) and _frs(r["down0"][c], 7).has(0)), "%s: unit %d begins going down (%s)" % [label, c, str(d0)])
		_check(_acts(r["run"][c]) == [1], "%s: foot unit %d runs on the walk frames" % [label, c])
		var f: Array = _acts(r["fighting"][c])
		_check(f.has(2) and f.has(8) and f.size() == 2, "%s: unit %d alternates attack and attack2 in a melee (%s)" % [label, c, str(f)])
		_check(_acts(r["fall0"][c]).has(9) and _acts(r["fall0"][c]).has(3), "%s: unit %d: half the dead fall forward (9), half play the death (3): %s" % [label, c, str(_acts(r["fall0"][c]))])
		_check(_frs(r["lying"][c], 9) == [5] and _frs(r["lying"][c], 3) == [2], "%s: unit %d: the bodies lie on the fall's last frame and the death's (%s / %s)" % [label, c, str(_frs(r["lying"][c], 9)), str(_frs(r["lying"][c], 3))])
	for c in [2, 3]:
		var s2: Array = _acts(r["shooting"][c])
		_check(s2.has(2) and s2.has(8), "%s: unit %d loads / nocks between shots (%s)" % [label, c, str(s2)])


func _run() -> void:
	UiScale._dpr_override = 1.0
	UiScale._touch_override = 0
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	_tables()
	var gpu: Dictionary = await _pass("gpu")
	_expect_on(gpu, "gpu on")
	var cpu: Dictionary = await _pass("cpu")
	_expect_old(cpu, "cpu (set dropped)")
	var con: Dictionary = await _pass("cpu_on")
	_expect_on(con, "cpu forced on")
	var same := true
	for st in gpu:
		for c in 4:
			if _acts(gpu[st][c]) != _acts(con[st][c]) or not _major_in(gpu[st][c], con[st][c]) or not _major_in(con[st][c], gpu[st][c]):
				same = false
				print("  paths differ at ", st, " unit ", c, ": ", gpu[st][c], " vs ", con[st][c])
	_check(same, "the gpu path and the cpu path (forced on) pick the same actions and frames in every state")
	var off: Dictionary = await _pass("gpu_off")
	_expect_old(off, "gpu --anim-pilot=0")
	var dead_i := -1
	for i in b.sim.n:
		if b.sim.state[i] == 4:
			dead_i = i
			break
	b.soldiers.upload()
	var sts: PackedInt32Array = b.soldiers._casualties(b.sim.state)
	_check(dead_i >= 0 and (sts[dead_i] & 15) == 4 and (sts[dead_i] >> 4) / 64 == 0, "a body lying long has no age code (state word %d)" % (sts[dead_i] if dead_i >= 0 else -1))
	SpriteOb.forced = -1
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)
