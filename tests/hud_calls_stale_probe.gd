extends SceneTree
## The stale raster icon (hudnum experiment): a Button given its icon by Kit.set_icon (IconRaster.RasterIcon) records the VECTOR
## stand-in when it first draws, before the raster atlas has rendered; nothing redraws it afterwards.
## godot --path . --resolution 1182x450 -s tests/hud_calls_PROBE_probe.gd
const Kit := preload("res://game/campaign/ui_kit.gd")
const IR := preload("res://game/campaign/icon_raster.gd")
var vp: RID

func cv(n: int = 3) -> int:
	for i in n:
		await process_frame
	return RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1182, 450))
	root.size = Vector2i(1182, 450)
	await process_frame
	await process_frame
	vp = root.get_viewport_rid()
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var hb := HBoxContainer.new()
	layer.add_child(hb)
	var btns: Array = []
	for ic in ["map", "menu", "units", "keys", "orders"]:
		var b := Button.new()
		b.text = "" if ic == "map" or ic == "menu" else ic
		Kit.set_icon(b, ic)
		hb.add_child(b)
		btns.append(b)
	# frames 1..: the buttons draw in the frame they are added (the atlas is only requested then)
	for i in 6:
		print("EXP stale frame ", i + 1, " calls=", await cv(1), " atlas ready=", IR._ready.size(), "/", IR._slots.size())
	print("EXP after 3 more frames, nothing touched: calls=", await cv(3))
	for k in btns.size():
		(btns[k] as Button).queue_redraw()
		print("EXP queue_redraw of button ", k, " (", (btns[k] as Button).text, "): calls=", await cv(2))
	# the same buttons again, created after the atlas holds the icons
	var hb2 := HBoxContainer.new()
	hb2.position = Vector2(0, 100)
	layer.add_child(hb2)
	for ic in ["map", "menu", "units", "keys", "orders"]:
		var b := Button.new()
		b.text = "" if ic == "map" or ic == "menu" else ic
		Kit.set_icon(b, ic)
		hb2.add_child(b)
	print("EXP 5 more buttons with the same icons, atlas ready: calls=", await cv(3), " (5 own = this minus the first row)")
	quit(0)
