extends SceneTree
## A card's draw sequence in a minimal scene (hudnum experiment): the commands of CardFace._draw for a plain card, 13 cards, as
## (a) one Control per card (as now), (b) all in one Control in the same order, (c) one Control, grouped by kind (rects, then textures,
## then badge shapes, then strings), (d) one card alone. Prints the canvas draw calls.
var vp: RID
var tex: Array = []
const N := 13

func cv() -> int:
	for i in 3:
		await process_frame
	return RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)

func _initialize() -> void:
	_run.call_deferred()

func card(c: CanvasItem, o: Vector2, i: int, glyph: String) -> void:
	var font := ThemeDB.fallback_font
	c.draw_rect(Rect2(o, Vector2(136, 34)), Color(0.13, 0.15, 0.13, 0.92))                       # bg
	c.draw_texture_rect(tex[i % tex.size()], Rect2(o + Vector2(3, 7), Vector2(20, 20)), false)   # marker
	c.draw_string(font, o + Vector2(26, 14), "Musket %d" % i, HORIZONTAL_ALIGNMENT_LEFT, 100, 13)   # name
	var br := Rect2(o + Vector2(26, 19), Vector2(14, 14))
	c.draw_rect(br, Color(0.3, 0.2, 0.1, 0.95))                                                  # badge plate
	c.draw_rect(br, Color(0.7, 0.5, 0.3), false, 1.0)                                            # badge rim
	var m := br.get_center()
	match glyph:
		"line":
			for k in 3:
				c.draw_line(m + Vector2(-5, -3 + 3 * k), m + Vector2(5, -3 + 3 * k), Color.WHITE, 1.2, true)
		"horse":
			c.draw_arc(m, 5.0, 2.7, 6.0, 10, Color.WHITE, 1.4, true)
			c.draw_line(m + Vector2(-5, 1), m + Vector2(-4, 5), Color.WHITE, 1.4, true)
			c.draw_line(m + Vector2(5, 1), m + Vector2(4, 5), Color.WHITE, 1.4, true)
		"scatter":
			for p in [Vector2(-3, -3), Vector2(2, -4), Vector2(4, 0), Vector2(-1, 0), Vector2(-4, 3), Vector2(2, 4)]:
				c.draw_circle(m + p, 1.2, Color.WHITE)
	c.draw_rect(Rect2(o + Vector2(0, 32), Vector2(136, 2)), Color(0.7, 0.5, 0.3, 0.9))           # role band
	c.draw_rect(Rect2(o + Vector2(42, 20), Vector2(90, 12)), Color(1, 1, 1, 0.1))                # headcount bar
	c.draw_rect(Rect2(o + Vector2(42, 20), Vector2(70, 12)), Color(0.35, 0.6, 1.0, 0.55))        # ... fill
	c.draw_string(font, o + Vector2(100, 30), "20", HORIZONTAL_ALIGNMENT_LEFT, -1, 11)           # ammo
	c.draw_string(font, o + Vector2(44, 30), "56", HORIZONTAL_ALIGNMENT_LEFT, -1, 11)            # count

func grouped(c: CanvasItem, glyphs: Array) -> void:
	var font := ThemeDB.fallback_font
	for i in N:
		var o := Vector2(i * 140, 0)
		c.draw_rect(Rect2(o, Vector2(136, 34)), Color(0.13, 0.15, 0.13, 0.92))
		c.draw_rect(Rect2(o + Vector2(26, 19), Vector2(14, 14)), Color(0.3, 0.2, 0.1, 0.95))
		c.draw_rect(Rect2(o + Vector2(0, 32), Vector2(136, 2)), Color(0.7, 0.5, 0.3, 0.9))
		c.draw_rect(Rect2(o + Vector2(42, 20), Vector2(90, 12)), Color(1, 1, 1, 0.1))
		c.draw_rect(Rect2(o + Vector2(42, 20), Vector2(70, 12)), Color(0.35, 0.6, 1.0, 0.55))
	for i in N:
		c.draw_texture_rect(tex[i % tex.size()], Rect2(Vector2(i * 140, 0) + Vector2(3, 7), Vector2(20, 20)), false)
	for i in N:
		c.draw_rect(Rect2(Vector2(i * 140, 0) + Vector2(26, 19), Vector2(14, 14)), Color(0.7, 0.5, 0.3), false, 1.0)
	for i in N:
		var m := Vector2(i * 140, 0) + Vector2(33, 26)
		match glyphs[i]:
			"line":
				for k in 3:
					c.draw_line(m + Vector2(-5, -3 + 3 * k), m + Vector2(5, -3 + 3 * k), Color.WHITE, 1.2, true)
			"horse":
				c.draw_arc(m, 5.0, 2.7, 6.0, 10, Color.WHITE, 1.4, true)
				c.draw_line(m + Vector2(-5, 1), m + Vector2(-4, 5), Color.WHITE, 1.4, true)
				c.draw_line(m + Vector2(5, 1), m + Vector2(4, 5), Color.WHITE, 1.4, true)
			"scatter":
				for p in [Vector2(-3, -3), Vector2(2, -4), Vector2(4, 0), Vector2(-1, 0), Vector2(-4, 3), Vector2(2, 4)]:
					c.draw_circle(m + p, 1.2, Color.WHITE)
	for i in N:
		c.draw_string(font, Vector2(i * 140, 0) + Vector2(26, 14), "Musket %d" % i, HORIZONTAL_ALIGNMENT_LEFT, 100, 13)
	for i in N:
		c.draw_string(font, Vector2(i * 140, 0) + Vector2(100, 30), "20", HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
		c.draw_string(font, Vector2(i * 140, 0) + Vector2(44, 30), "56", HORIZONTAL_ALIGNMENT_LEFT, -1, 11)

func run_case(name: String, glyphs: Array, ntex: int) -> void:
	tex.clear()
	for k in ntex:
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 1, k / 8.0))
		tex.append(ImageTexture.create_from_image(img))
	# (a) one Control per card
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var host := Control.new()
	layer.add_child(host)
	for i in N:
		var c := Control.new()
		c.position = Vector2(i * 140 % 1120, 0)
		c.size = Vector2(136, 34)
		host.add_child(c)
		c.draw.connect(func(): card(c, Vector2.ZERO, i, glyphs[i]))
	print("EXP [", name, "] (a) one Control per card, as now: ", await cv())
	layer.queue_free()
	await process_frame
	# (b) one Control, same order
	layer = CanvasLayer.new()
	root.add_child(layer)
	var one := Control.new()
	one.size = Vector2(1900, 40)
	layer.add_child(one)
	one.draw.connect(func(): for i in N: card(one, Vector2(i * 140, 0), i, glyphs[i]))
	print("EXP [", name, "] (b) one Control, same order per card: ", await cv())
	layer.queue_free()
	await process_frame
	# (c) one Control, grouped by kind
	layer = CanvasLayer.new()
	root.add_child(layer)
	var g := Control.new()
	g.size = Vector2(1900, 40)
	layer.add_child(g)
	g.draw.connect(func(): grouped(g, glyphs))
	print("EXP [", name, "] (c) one Control, grouped by kind (rects, textures, rims, badge shapes, strings): ", await cv())
	layer.queue_free()
	await process_frame
	# (d) one card alone
	layer = CanvasLayer.new()
	root.add_child(layer)
	var d := Control.new()
	d.size = Vector2(136, 34)
	layer.add_child(d)
	d.draw.connect(func(): card(d, Vector2.ZERO, 0, glyphs[0]))
	print("EXP [", name, "] (d) one card alone: ", await cv())
	layer.queue_free()
	await process_frame

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1182, 450))
	root.size = Vector2i(1182, 450)
	await process_frame
	await process_frame
	vp = root.get_viewport_rid()
	var town := ["horse", "horse", "line", "line", "line", "line", "horse", "line", "scatter", "line", "line", "scatter", "line"]   # (the town case's roles' glyph kinds)
	var lines := []
	for i in N:
		lines.append("line")
	await run_case("town-like roles, 3 marker textures", town, 3)
	await run_case("all line badges, 1 marker texture", lines, 1)
	quit(0)
