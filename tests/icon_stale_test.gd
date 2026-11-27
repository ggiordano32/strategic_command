extends SceneTree
## IconRaster tells whoever drew an icon as vectors (its key not ready yet) once the atlas has it (the battle HUD's
## 182 stale vector-icon draw calls, 2026-11-27), headless:
##   godot --headless --script res://tests/icon_stale_test.gd
## The state is static, so the test drives the atlas frame by hand: _flush() (what the deferred call does at the
## frame's end) and _rendered() (what frame_post_draw does).
const IconRaster := preload("res://game/campaign/icon_raster.gd")

var _ok := true
var _n := 0
var _changed := 0


func _check(c: bool, what: String) -> void:
	if not c:
		_ok = false
		_n += 1
		print("FAIL: ", what)


func _on_changed() -> void:
	_changed += 1


func _stale_count() -> int:
	var n := 0
	for k in IconRaster._stale:
		n += (IconRaster._stale[k] as Dictionary).size()
	return n


func _atlas_frame() -> void:
	IconRaster._flush()
	IconRaster._rendered()


func _init() -> void:
	await process_frame
	IconRaster._forget()
	IconRaster.enabled = true

	# (1) a RasterIcon whose draw fell back emits changed exactly once when the key turns ready
	var t := IconRaster.tex("ship", 19) as IconRaster.RasterIcon
	t.changed.connect(_on_changed)
	var c1 := Control.new()
	root.add_child(c1)
	t.draw_rect(c1.get_canvas_item(), Rect2(0, 0, 19, 19), false)
	_check(_stale_count() == 1, "fallback draw remembered once")
	t.draw_rect(c1.get_canvas_item(), Rect2(0, 0, 19, 19), false)
	_check(_stale_count() == 1, "a second fallback draw of the same object is not remembered twice")
	_atlas_frame()
	_check(_changed == 1, "changed emitted exactly once (%d)" % _changed)

	# (2) a draw after that comes from the atlas and remembers nothing
	t.draw_rect(c1.get_canvas_item(), Rect2(0, 0, 19, 19), false)
	_check(_stale_count() == 0 and IconRaster._stale.is_empty(), "draw after ready remembers nothing")
	_atlas_frame()
	_check(_changed == 1, "no second changed after ready (%d)" % _changed)

	# (3) a CanvasItem passed through draw_icon gets exactly one redraw
	var c3 := _Counter.new()
	root.add_child(c3)
	await process_frame
	var base := c3.draws
	IconRaster.draw_icon(c3, "upgrade", Rect2(0, 0, 15, 15), Color.WHITE)
	IconRaster.draw_icon(c3, "upgrade", Rect2(0, 0, 15, 15), Color.WHITE)
	_check(_stale_count() == 1, "draw_icon remembers the canvas item once")
	_atlas_frame()
	await process_frame
	await process_frame
	_check(c3.draws - base == 1, "canvas item redrawn exactly once (%d)" % (c3.draws - base))
	_check(_stale_count() == 0, "list emptied after the key is ready")

	# (4) an icon first drawn after its key is ready is never remembered
	IconRaster.draw_icon(c3, "upgrade", Rect2(0, 0, 15, 15), Color.WHITE)
	var t4 := IconRaster.tex("ship", 19)
	t4.draw_rect(c1.get_canvas_item(), Rect2(0, 0, 19, 19), false)
	_check(_stale_count() == 0, "icons drawn after ready are not remembered")

	# (5) a control freed before the key turns ready is skipped without an error
	var c5 := Control.new()
	root.add_child(c5)
	IconRaster.draw_icon(c5, "sword", Rect2(0, 0, 17, 17), Color.WHITE)
	var t5 := IconRaster.tex("sword", 17)
	t5.draw_rect(c1.get_canvas_item(), Rect2(0, 0, 17, 17), false)
	_check(_stale_count() == 2, "two remembered before the free (%d)" % _stale_count())
	c5.free()
	t5 = null
	_atlas_frame()
	_check(_stale_count() == 0, "freed objects skipped, list emptied")

	# (6) enabled false: nothing remembered
	IconRaster.enabled = false
	var t6 := IconRaster.tex("shield", 21)
	t6.draw_rect(c1.get_canvas_item(), Rect2(0, 0, 21, 21), false)
	IconRaster.draw_icon(c3, "shield", Rect2(0, 0, 21, 21), Color.WHITE)
	_check(_stale_count() == 0, "enabled false remembers nothing")
	IconRaster.enabled = true

	# (7) _forget empties the list
	var t7 := IconRaster.tex("flag", 23)
	t7.draw_rect(c1.get_canvas_item(), Rect2(0, 0, 23, 23), false)
	_check(_stale_count() == 1, "one remembered before forget")
	IconRaster._forget()
	_check(IconRaster._stale.is_empty(), "_forget empties the list")

	print("RESULT: PASS" if _ok else "RESULT: FAIL (%d)" % _n)
	quit(0 if _ok else 1)


class _Counter extends Control:
	var draws := 0

	func _draw() -> void:
		draws += 1
