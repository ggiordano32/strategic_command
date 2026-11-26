extends SceneTree
## The last tier against the far figure (docs/design/art_pipeline.md "The last tier"; needs a window):
##   godot --path . --resolution 1280x720 -s tests/tiny_switch_shot.gd -- --soldiers=gpu --quality=high --key=musketeers [--out=DIR --tag=before]
## A formed unit of `key` (72 men, side 0, flat ground) paused; on the same frame the far figure and the last tier forced, at a man of 7.5 px:
## the mean luminance of the unit's patch and the share of dark pixels in it ("SWITCH key lum_far lum_tiny ratio dark_far dark_tiny"), and
## with --out the pair just either side of the unforced switch (6.7 px the last tier, 8.3 px the far figure) as DIR/<tag>_<key>_{tiny,far}.png,
## the patch cropped and enlarged 4x.
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const Figures3D := preload("res://game/figures3d.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const SoldierLayerRef := preload("res://game/soldier_layer.gd")
const Terrain := preload("res://sim/terrain.gd")
const UT := preload("res://sim/unit_types.gd")

var b
var key := "musketeers"
var unit := ""
var out := ""
var tag := "x"
var dark_lum := 0.20


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--key="): key = v
		elif a.begins_with("--unit="): unit = v
		elif a.begins_with("--out="): out = v
		elif a.begins_with("--tag="): tag = v
	if unit == "":
		unit = key
	Figures3D.force_on = true
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _lum(c: Color) -> float:
	return c.r * 0.3 + c.g * 0.59 + c.b * 0.11


func _set_px(target: float) -> void:
	var v = b.view3d
	for i in 3:
		var cur: float = v.figures.man_px()
		b._zoom_at(b.get_viewport_rect().size * 0.5, target / cur)
		await _f(3)


func _patch(rect: Rect2i, img: Image) -> Array:
	var n := 0
	var s := 0.0
	var d := 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var l := _lum(img.get_pixel(x, y))
			n += 1
			s += l
			if l < dark_lum:
				d += 1
	return [s / float(maxi(n, 1)), float(d) / float(maxi(n, 1))]


## The team colour share of a patch: the fraction of its pixels whose hue is within 25 degrees of the owner's colour and whose saturation is over 0.35.
func _share(rect: Rect2i, img: Image, owner_col: Color) -> float:
	var n := 0
	var k := 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var c := img.get_pixel(x, y)
			n += 1
			if c.s > 0.35:
				var dh := absf(c.h - owner_col.h)
				dh = minf(dh, 1.0 - dh)
				if dh * 360.0 <= 25.0:
					k += 1
	return float(k) / float(maxi(n, 1))


func _run() -> void:
	await _f(3)
	var ty := UT.index_of(unit)
	if ty < 0:
		print("SWITCH %s no unit of that name" % key)
		quit(1)
		return
	var ud := Scenarios.unit(0, ty, 72, 60, 50, Scenarios.FACE_DOWN)
	b = Battle.new()
	b.custom_scenario = {"width_m": 120, "height_m": 100, "ai_sides": [], "units": [ud, Scenarios.unit(0, UT.index_of("musketeers"), 6, 100, 90, Scenarios.FACE_DOWN)], "orders": [], "terrain": {"kind": Terrain.K_FLAT}}
	b.seed_value = 3
	b.dive = false
	root.add_child(b)
	await _f(40)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	b.sim.sup_on = 1
	for u in b.sim.n_units:
		b.sim.u_ftarget[u] = -1
	b.soldiers.upload()
	b._fit_camera()
	var v = b.view3d
	var bx := [1e9, 1e9, -1e9, -1e9]   # the men of unit 0 on the ground (m)
	for i in b.sim.n:
		if b.sim.unit_of[i] == 0:
			bx[0] = minf(bx[0], b.sim.pos_x[i] / 1024.0)
			bx[1] = minf(bx[1], b.sim.pos_y[i] / 1024.0)
			bx[2] = maxf(bx[2], b.sim.pos_x[i] / 1024.0)
			bx[3] = maxf(bx[3], b.sim.pos_y[i] / 1024.0)
	b._cam_to(Vector2((float(bx[0]) + float(bx[2])) * 0.5, (float(bx[1]) + float(bx[3])) * 0.5) * Battle.PX_PER_M)
	await _f(10)
	if v.figures == null or not v.figures.mmis.has(key):
		print("SWITCH %s no figures (pack key missing)" % key)
		quit(1)
		return
	Figures3D.force_tier = 2
	await _set_px(7.5)
	var update_rect := func() -> Rect2i:
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for cx in [bx[0], bx[2]]:
			for cy in [bx[1], bx[3]]:
				var g: float = BoardView.ground_m(Vector2(cx, cy) * Battle.PX_PER_M)
				var q: Vector2 = v.cam.unproject_position(Vector3(cx, g, cy))
				mn = Vector2(minf(mn.x, q.x), minf(mn.y, q.y))
				mx = Vector2(maxf(mx.x, q.x), maxf(mx.y, q.y))
		var sz := Vector2(v.get_viewport().get_visible_rect().size)
		mn = Vector2(maxf(mn.x, 0.0), maxf(mn.y - 8.0, 0.0))
		mx = Vector2(minf(mx.x, sz.x - 1.0), minf(mx.y + 2.0, sz.y - 1.0))
		var k := float(root.get_texture().get_image().get_width()) / sz.x   # (the image is in pixels, the camera's projection in the viewport's units)
		mn *= k
		mx *= k
		return Rect2i(Vector2i(mn), Vector2i(mx - mn))
	var rect: Rect2i = update_rect.call()
	Figures3D.force_tiny = 0
	await _f(8)
	var img_far: Image = root.get_texture().get_image()
	if out != "": img_far.save_png(out + "/full.png")
	Figures3D.force_tiny = 1
	await _f(8)
	var img_tiny: Image = root.get_texture().get_image()
	var pf := _patch(rect, img_far)
	var pt := _patch(rect, img_tiny)
	var owner_col: Color = SoldierLayerRef.palette_texture().get_image().get_pixel(0, int(v.figures.sl._pal_rows[0]))
	var sh_f := _share(rect, img_far, owner_col)
	var sh_t := _share(rect, img_tiny, owner_col)
	print("SHARE %s mount=%d share_far=%.4f share_tiny=%.4f ratio=%.3f owner=%s" % [key, UT.stat(ty, "mount"), sh_f, sh_t, sh_t / maxf(sh_f, 0.0001), owner_col.to_html(false)])
	print("SWITCH %s man_px=%.2f rect=%s lum_far=%.4f lum_tiny=%.4f ratio=%.3f dark_far=%.3f dark_tiny=%.3f dark_ratio=%.3f" % [key, v.figures.man_px(), str(rect), pf[0], pt[0], pt[0] / pf[0], pf[1], pt[1], pt[1] / maxf(pf[1], 0.001)])
	if out != "":
		Figures3D.force_tiny = -1
		for pair in [["tiny", 6.7], ["far", 8.3]]:
			await _set_px(float(pair[1]))
			rect = update_rect.call()
			await _f(8)
			var im: Image = root.get_texture().get_image()
			print("  %s: man_px=%.2f tiny=%s" % [pair[0], v.figures.man_px(), str(v.figures.tiny)])
			var c: Image = im.get_region(rect)
			c.resize(c.get_width() * 4, c.get_height() * 4, Image.INTERPOLATE_NEAREST)
			c.save_png("%s/%s_%s_%s.png" % [out, tag, key, pair[0]])
	quit(0)
