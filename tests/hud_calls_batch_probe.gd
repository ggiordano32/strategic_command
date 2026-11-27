extends SceneTree
## What breaks the canvas batch (hudnum experiment): N copies of a draw command in one Control (or one per Control), the canvas draw calls of the frame.
## godot --path . --resolution 1182x450 -s tests/hud_calls_PROBE_probe.gd ; prints "EXP <case> N=<n> calls=<cv>".
var vp: RID
var tex: Texture2D
var tex2: Texture2D
const N := 20

func cv() -> int:
	await process_frame
	await process_frame
	await process_frame
	return RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)

func one(name: String, f: Callable, n: int = N) -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var c := Control.new()
	c.size = Vector2(1000, 400)
	layer.add_child(c)
	c.draw.connect(func(): f.call(c, n))
	c.queue_redraw()
	var base := await cv()
	print("EXP ", name, " N=", n, " calls=", base)
	layer.queue_free()
	await process_frame

## one Control per repetition, `f(c, i)`; `mid` (optional) a Control added between them
func many(name: String, f: Callable, setup: Callable = Callable(), n: int = N) -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var host := Control.new()
	layer.add_child(host)
	for i in n:
		var c := Control.new()
		c.position = Vector2(8 + i * 40, 10)
		c.size = Vector2(36, 30)
		if setup.is_valid():
			setup.call(c, i)
		host.add_child(c)
		c.draw.connect(func(): f.call(c, i))
	var base := await cv()
	print("EXP ", name, " N=", n, " calls=", base)
	layer.queue_free()
	await process_frame

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1182, 450))
	root.size = Vector2i(1182, 450)
	await process_frame
	await process_frame
	vp = root.get_viewport_rid()
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	tex = ImageTexture.create_from_image(img)
	tex2 = ImageTexture.create_from_image(img)
	var font := ThemeDB.fallback_font
	print("EXP empty layer calls=", await cv())
	await one("rects same colour", func(c, n): for i in n: c.draw_rect(Rect2(i * 40, 10, 30, 20), Color(1, 0, 0)))
	await one("rects different colours", func(c, n): for i in n: c.draw_rect(Rect2(i * 40, 10, 30, 20), Color(i / 20.0, 0, 0)))
	await one("rect outlines (filled=false, 1px)", func(c, n): for i in n: c.draw_rect(Rect2(i * 40, 10, 30, 20), Color.RED, false, 1.0))
	await one("strings only", func(c, n): for i in n: c.draw_string(font, Vector2(i * 40, 20), "ab%d" % i, HORIZONTAL_ALIGNMENT_LEFT, -1, 13))
	await one("strings in two sizes alternating", func(c, n): for i in n: c.draw_string(font, Vector2(i * 40, 20), "ab", HORIZONTAL_ALIGNMENT_LEFT, -1, 13 if i % 2 == 0 else 11))
	await one("rect, string, rect, string", func(c, n): for i in n:
		c.draw_rect(Rect2(i * 40, 10, 30, 20), Color(0.2, 0.2, 0.2))
		c.draw_string(font, Vector2(i * 40, 20), "ab", HORIZONTAL_ALIGNMENT_LEFT, -1, 13))
	await one("all rects, then all strings", func(c, n):
		for i in n: c.draw_rect(Rect2(i * 40, 10, 30, 20), Color(0.2, 0.2, 0.2))
		for i in n: c.draw_string(font, Vector2(i * 40, 20), "ab", HORIZONTAL_ALIGNMENT_LEFT, -1, 13))
	await one("texture_rect same texture", func(c, n): for i in n: c.draw_texture_rect(tex, Rect2(i * 40, 10, 30, 20), false))
	await one("texture_rect same texture, varied modulate", func(c, n): for i in n: c.draw_texture_rect(tex, Rect2(i * 40, 10, 30, 20), false, Color(i / 20.0, 1, 1)))
	await one("texture_rect two textures alternating", func(c, n): for i in n: c.draw_texture_rect(tex if i % 2 == 0 else tex2, Rect2(i * 40, 10, 30, 20), false))
	await one("rect, texture, rect, texture", func(c, n): for i in n:
		c.draw_rect(Rect2(i * 40, 10, 30, 20), Color(0.2, 0.2, 0.2))
		c.draw_texture_rect(tex, Rect2(i * 40, 10, 30, 20), false))
	await one("lines antialiased", func(c, n): for i in n: c.draw_line(Vector2(i * 40, 10), Vector2(i * 40 + 30, 30), Color.WHITE, 1.5, true))
	await one("lines not antialiased", func(c, n): for i in n: c.draw_line(Vector2(i * 40, 10), Vector2(i * 40 + 30, 30), Color.WHITE, 1.5, false))
	await one("lines width 1 not aa", func(c, n): for i in n: c.draw_line(Vector2(i * 40, 10), Vector2(i * 40 + 30, 30), Color.WHITE, 1.0, false))
	await one("polyline antialiased", func(c, n): for i in n: c.draw_polyline(PackedVector2Array([Vector2(i * 40, 10), Vector2(i * 40 + 15, 30), Vector2(i * 40 + 30, 10)]), Color.WHITE, 1.6, true))
	await one("polyline not aa", func(c, n): for i in n: c.draw_polyline(PackedVector2Array([Vector2(i * 40, 10), Vector2(i * 40 + 15, 30), Vector2(i * 40 + 30, 10)]), Color.WHITE, 1.6, false))
	await one("arcs antialiased", func(c, n): for i in n: c.draw_arc(Vector2(i * 40 + 15, 20), 10.0, 0.0, 3.0, 10, Color.WHITE, 1.5, true))
	await one("circles", func(c, n): for i in n: c.draw_circle(Vector2(i * 40 + 15, 20), 8.0, Color.WHITE))
	await one("colored polygons", func(c, n): for i in n: c.draw_colored_polygon(PackedVector2Array([Vector2(i * 40, 10), Vector2(i * 40 + 15, 30), Vector2(i * 40 + 30, 10)]), Color.WHITE))
	await one("rect, aa line, rect, aa line", func(c, n): for i in n:
		c.draw_rect(Rect2(i * 40, 10, 30, 20), Color(0.2, 0.2, 0.2))
		c.draw_line(Vector2(i * 40, 10), Vector2(i * 40 + 30, 30), Color.WHITE, 1.5, true))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.2, 0.2, 0.2)
	await one("styleboxflat plain", func(c, n): for i in n: c.draw_style_box(sb, Rect2(i * 40, 10, 30, 20)))
	var sb2 := StyleBoxFlat.new()
	sb2.bg_color = Color(0.2, 0.2, 0.2)
	sb2.set_corner_radius_all(5)
	sb2.set_border_width_all(1)
	sb2.border_color = Color.GOLD
	await one("styleboxflat rounded + border", func(c, n): for i in n: c.draw_style_box(sb2, Rect2(i * 40, 10, 30, 20)))
	var sb3 := sb2.duplicate()
	sb3.anti_aliasing = false
	await one("styleboxflat rounded + border, aa off", func(c, n): for i in n: c.draw_style_box(sb3, Rect2(i * 40, 10, 30, 20)))
	await many("one Control per rect", func(c, _i): c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.2, 0.2, 0.2)))
	await many("one Control per rect, clip_contents on each", func(c, _i): c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.2, 0.2, 0.2)), func(c, _i): c.clip_contents = true)
	await many("one Control per (rect + string)", func(c, _i):
		c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.2, 0.2, 0.2))
		c.draw_string(font, Vector2(2, 14), "ab", HORIZONTAL_ALIGNMENT_LEFT, -1, 13))
	await many("one Control per rect, odd ones with a ColorRect child", func(c, _i): c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.2, 0.2, 0.2)), func(c, i):
		if i % 2 == 0:
			var k := ColorRect.new()
			k.size = Vector2(4, 4)
			c.add_child(k))
	await many("one Control per rect, each with material", func(c, _i): c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.2, 0.2, 0.2)), func(c, i):
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD if i % 2 == 0 else CanvasItemMaterial.BLEND_MODE_MIX
		c.material = m)
	await many("one Control per rect, modulate varied", func(c, _i): c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.2, 0.2, 0.2)), func(c, i): c.modulate = Color(1, 1, 1, 1.0 - i * 0.02))
	await many("one Control per rect, self_modulate varied", func(c, _i): c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.2, 0.2, 0.2)), func(c, i): c.self_modulate = Color(1, 1, 1, 1.0 - i * 0.02))
	await many("Buttons text only (default theme)", func(_c, _i): pass, func(_c, _i): pass)
	quit(0)
