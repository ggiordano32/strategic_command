extends SceneTree
## The role badge's glyph comes from the icon atlas (the unit cards' draw calls, 2026-11-27), headless:
##   godot --headless --script res://tests/role_badge_bake_test.gd
## Names "role:<glyph>" are a second source of IconRaster; a badge drawn before its key is ready is drawn as vectors,
## remembered once and redrawn once when the atlas has it. The test drives the atlas frame by hand (_flush, _rendered).
const IconRaster := preload("res://game/campaign/icon_raster.gd")
const RoleBadge := preload("res://game/role_badge.gd")
const UT := preload("res://sim/unit_types.gd")
const RoleTile := preload("res://game/role_tile.gd")
const Hud := preload("res://game/hud.gd")

var _ok := true
var _n := 0


func _check(c: bool, what: String) -> void:
	if not c:
		_ok = false
		_n += 1
		print("FAIL: ", what)


func _stale_count() -> int:
	var n := 0
	for k in IconRaster._stale:
		n += (IconRaster._stale[k] as Dictionary).size()
	return n


func _atlas_frame() -> void:
	IconRaster._flush()
	IconRaster._rendered()


func _key(glyph: String, side: float) -> String:
	return "role:%s@%d" % [glyph, ceili(side * IconRaster.screen_scale() - 0.01)]


func _init() -> void:
	await process_frame
	IconRaster._forget()
	IconRaster.enabled = true
	var rc := Rect2(3, 3, 14, 14)
	var c0 := Control.new()
	root.add_child(c0)

	# (a) every glyph of UT.ROLES gets a key and a slot, and turns ready
	var glyphs := {}
	for r in UT.ROLES:
		glyphs[str(UT.ROLES[r]["glyph"])] = true
	_check(glyphs.size() >= 8, "the roles name several glyphs (%d)" % glyphs.size())
	for g in glyphs:
		_check(not IconRaster.draw_baked(c0, "role:" + str(g), rc, Color.WHITE), "not ready: vectors, false (%s)" % g)
	for g in glyphs:
		_check(IconRaster._slots.has(_key(str(g), 14.0)), "a slot for %s" % g)
	_atlas_frame()
	for g in glyphs:
		_check(IconRaster._ready.has(_key(str(g), 14.0)), "ready: %s" % g)
		_check(IconRaster.draw_baked(c0, "role:" + str(g), rc, Color.WHITE), "ready: one quad, true (%s)" % g)
	_check(_stale_count() == 0, "nothing remembered after ready")

	# (b) a Control drawing a badge before the key is ready: remembered once, redrawn exactly once, nothing after
	IconRaster._forget()
	IconRaster._flush_on = true   # (no deferred flush: the atlas frame below is driven by hand)
	var c1 := _Badge.new()
	root.add_child(c1)
	await process_frame
	await process_frame
	var base := c1.draws
	_check(base >= 1, "the control drew (%d)" % base)
	_check(_stale_count() == 1, "badge remembered the control once (%d)" % _stale_count())
	c1.queue_redraw()
	await process_frame
	_check(_stale_count() == 1, "a second fallback draw does not remember it twice (%d)" % _stale_count())
	base = c1.draws
	_atlas_frame()
	await process_frame
	await process_frame
	_check(c1.draws - base == 1, "redrawn exactly once when ready (%d)" % (c1.draws - base))
	_check(_stale_count() == 0, "nothing remembered on the draw after ready")
	_atlas_frame()
	await process_frame
	_check(c1.draws - base == 1, "no second redraw (%d)" % (c1.draws - base))

	# (c) enabled false: nothing asked or remembered
	IconRaster._forget()
	IconRaster.enabled = false
	_check(not IconRaster.draw_baked(c0, "role:line", rc, Color.WHITE), "disabled: false")
	var c2 := _Badge.new()
	root.add_child(c2)
	await process_frame
	await process_frame
	_check(c2.draws >= 1, "the control drew with the atlas off")
	_check(IconRaster._slots.is_empty() and IconRaster._queued.is_empty() and _stale_count() == 0, "disabled: nothing asked or remembered")
	IconRaster.enabled = true

	# (d) a badge bigger than MAX_PX asks nothing (and one under 4 px: 1 physical px)
	var bs := (IconRaster.MAX_PX + 40) / IconRaster.screen_scale()   # (physical pixels: past MAX_PX at any screen scale)
	var big := Rect2(0, 0, bs, bs)
	_check(not IconRaster.draw_baked(c0, "role:line", big, Color.WHITE), "too big: false")
	_check(not IconRaster.draw_baked(c0, "role:line", Rect2(0, 0, 1.0 / IconRaster.screen_scale(), 1.0 / IconRaster.screen_scale()), Color.WHITE), "too small: false")
	_check(IconRaster._slots.is_empty() and IconRaster._queued.is_empty() and _stale_count() == 0, "too big / small: nothing asked")

	# (e) a moved item redraws once and its quad is snapped again (the notification of the transform), an idle one does not
	IconRaster._forget()
	IconRaster.enabled = true
	IconRaster._flush_on = true
	IconRaster.draw_baked(c0, "role:" + str(UT.ROLES["guns_field"]["glyph"]), rc, Color.WHITE)
	_atlas_frame()   # the glyph of the role is ready at 14 px
	var par := Control.new()
	par.position = Vector2(10.3, 7.6)
	root.add_child(par)
	var tile := RoleTile.new("guns_field", 14.0)
	tile.size = Vector2(14, 14)
	par.add_child(tile)
	var face := Hud.CardFace.new()   # (the card alone: a few lines)
	face.role = "guns_field"
	face.size = Vector2(120, 40)
	face.position = Vector2(0, 20)
	par.add_child(face)
	var stand := _Badge.new()   # (the same two lines on a minimal drawer: stands in for the sea's face, which needs a sim)
	stand.size = Vector2(20, 20)
	stand.position = Vector2(0, 70)
	par.add_child(stand)
	var counts := {"tile": 0, "face": 0, "stand": 0}
	tile.draw.connect(func(): counts["tile"] += 1)
	face.draw.connect(func(): counts["face"] += 1)
	stand.draw.connect(func(): counts["stand"] += 1)
	var items := {"tile": tile, "face": face, "stand": stand}
	for _i in 4:
		await process_frame
	_check(IconRaster._ready.has(_key(str(UT.ROLES["guns_field"]["glyph"]), 14.0)), "(e) the key is ready")
	var rcs := {"tile": Rect2(0, 0, 14, 14), "face": Rect2(0, 0, 14, 14), "stand": Rect2(3, 3, 14, 14)}
	for k in items:   # one draw after ready, then the draws are quads
		(items[k] as Control).queue_redraw()
	await process_frame
	await process_frame
	var before := counts.duplicate()
	for _i in 10:
		await process_frame
	for k in items:
		_check(counts[k] == before[k], "(e1) %s: no draw over 10 idle frames (%d)" % [k, counts[k] - before[k]])
	_check(tile.draw.get_connections().size() >= 1, "(e) the tile is connected")
	par.position += Vector2(0.4, 0.3)
	await process_frame
	await process_frame
	for k in items:
		_check(counts[k] - before[k] == 1, "(e2) %s: exactly one draw after the parent moved (%d)" % [k, counts[k] - before[k]])
		_check(_snapped(items[k], rcs[k], 14), "(e2) %s: the snapped quad is on a whole device pixel" % k)
	# (e3) a HFlowContainer re-sorting after a sibling is hidden
	var flow := HFlowContainer.new()
	flow.size = Vector2(200, 100)
	flow.position = Vector2(0.37, 0.61)
	root.add_child(flow)
	var sib := Control.new()
	sib.custom_minimum_size = Vector2(11.3, 20)
	flow.add_child(sib)
	var holder := Control.new()   # (the flow moves the wrapper; the tile itself only follows its parent: no redraw of its own)
	holder.custom_minimum_size = Vector2(30, 20)
	flow.add_child(holder)
	var tile2 := RoleTile.new("guns_field", 14.0)
	tile2.size = Vector2(14, 14)
	holder.add_child(tile2)
	var n2 := [0]
	tile2.draw.connect(func(): n2[0] += 1)
	for _i in 5:
		await process_frame
	var b2: int = n2[0]
	for _i in 10:
		await process_frame
	_check(n2[0] == b2, "(e1) flow tile: no draw over 10 idle frames (%d)" % (n2[0] - b2))
	sib.hide()
	await process_frame
	await process_frame
	_check(n2[0] - b2 == 1, "(e3) flow tile: exactly one draw after the re-sort (%d)" % (n2[0] - b2))
	_check(_snapped(tile2, Rect2(Vector2.ZERO, tile2.size), 14), "(e3) flow tile: snapped to a whole device pixel after the re-sort")
	_check(IconRaster._stale.is_empty() or _stale_count() == 0, "(e) nothing remembered")

	print("RESULT: PASS" if _ok else "RESULT: FAIL (%d)" % _n)
	quit(0 if _ok else 1)


## The device-space top-left of the snapped quad has no fraction and the quad is px x px device pixels.
func _snapped(ci: Control, r: Rect2, px: int) -> bool:
	var d := IconRaster.snap_dst(ci, r, px)
	if d.size == Vector2.ZERO:
		return false
	var xf := root.get_final_transform() * ci.get_global_transform_with_canvas()
	var tl := xf * d.position
	var br := xf * d.end
	var okp := absf(tl.x - roundf(tl.x)) < 0.01 and absf(tl.y - roundf(tl.y)) < 0.01
	var oks := absf(absf(br.x - tl.x) - px) < 0.01 and absf(absf(br.y - tl.y) - px) < 0.01
	return okp and oks


class _Badge extends Control:
	var draws := 0

	func _init() -> void:
		set_notify_transform(true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED:
			queue_redraw()

	func _draw() -> void:
		draws += 1
		RoleBadge.draw_badge(self, "guns_field", Rect2(3, 3, 14, 14))
