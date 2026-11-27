extends SceneTree
## The HUD plate button's calls (hudnum experiment): Button + BTheme.plate (RuleBox: a fill, two ring polylines) + text, N of them,
## against a default-theme Button, a Button with a RuleBox only, and a RuleBox with marks (a panel).
const BTheme := preload("res://game/battle_theme.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
var vp: RID

func cv() -> int:
	for i in 4:
		await process_frame
	return RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)

func _initialize() -> void:
	_run.call_deferred()

func case(name: String, mk: Callable, n: int = 9) -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var hb := HBoxContainer.new()
	layer.add_child(hb)
	for i in n:
		hb.add_child(mk.call(i))
	print("EXP ", name, " N=", n, " calls=", await cv())
	layer.queue_free()
	await process_frame

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1182, 450))
	root.size = Vector2i(1182, 450)
	await process_frame
	await process_frame
	vp = root.get_viewport_rid()
	await case("default Button with text", func(i): var b := Button.new(); b.text = "Btn %d" % i; return b)
	await case("BTheme.plate Button with text", func(i): var b := Button.new(); b.text = "Btn %d" % i; BTheme.plate(b); return b)
	await case("BTheme.plate Button, no text", func(_i): var b := Button.new(); b.custom_minimum_size = Vector2(40, 30); BTheme.plate(b); return b)
	await case("Panel with RuleBox (no marks)", func(_i): var p := Panel.new(); p.custom_minimum_size = Vector2(40, 30); p.add_theme_stylebox_override("panel", Kit.rule_box(Color(0.1, 0.1, 0.1), 4.0, 5, Color.GOLD)); return p)
	await case("Panel with RuleBox (marks)", func(_i): var p := Panel.new(); p.custom_minimum_size = Vector2(40, 30); p.add_theme_stylebox_override("panel", Kit.rule_box(Color(0.1, 0.1, 0.1), 4.0, 5, Color.GOLD, true)); return p)
	await case("Panel with band_box (wood)", func(_i): var p := Panel.new(); p.custom_minimum_size = Vector2(40, 30); p.add_theme_stylebox_override("panel", Kit.band_box(Color(0.1, 0.1, 0.1))); return p, 1)
	await case("Panel with StyleBoxFlat rounded+border (the old plate)", func(_i):
		var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.1, 0.1, 0.1); sb.set_corner_radius_all(5); sb.set_border_width_all(1); sb.border_color = Color.GOLD
		var p := Panel.new(); p.custom_minimum_size = Vector2(40, 30); p.add_theme_stylebox_override("panel", sb); return p)
	quit(0)
