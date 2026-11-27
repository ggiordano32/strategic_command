extends SceneTree
## Does a hide / show change the canvas draw calls of plain Buttons? (hudnum experiment)
var vp: RID

func cv() -> int:
	await process_frame
	await process_frame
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
	var rc := Control.new()
	rc.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(rc)
	var hb := HBoxContainer.new()
	rc.add_child(hb)
	for i in 9:
		var bt := Button.new()
		bt.text = "Btn %d" % i
		hb.add_child(bt)
	print("EXP buttons: ", await cv())
	print("EXP again: ", await cv())
	hb.visible = false
	print("EXP hidden: ", await cv())
	hb.visible = true
	print("EXP shown: ", await cv())
	rc.visible = false
	print("EXP root hidden: ", await cv())
	rc.visible = true
	print("EXP root shown: ", await cv())
	quit(0)
