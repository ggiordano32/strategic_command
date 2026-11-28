extends SceneTree
## A picture of the "Forming" mark (docs/design/battle_sim.md "Shot forms across the street when charged", the view's mark): the
## street-form set piece run until the musketeers' line has been formed a moment, the unit selected, the HUD and marks on.
##   godot --path . --resolution 1280x720 -s tests/street_form_mark_shot.gd -- --out=DIR --soldiers=gpu --quality=high [--seed=11] [--after=15]
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")

var out := "user://"
var p_seed := 11
var after := 15
var zoom := 2.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="):
			out = v.trim_suffix("/") + "/"
			DirAccess.make_dir_recursive_absolute(out)
		elif a.begins_with("--seed="): p_seed = int(v)
		elif a.begins_with("--after="): after = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(4)
	var sc := Scenarios.cover_town(UT.index_of("musketeers"), UT.index_of("heavy"), 60, 120)
	var d: Dictionary = sc["units"][0]
	var a: Dictionary = sc["units"][1]
	var dx := int(a["x_m"]) - int(d["x_m"])
	var dy := int(a["y_m"]) - int(d["y_m"])
	var l := maxi(FM.isqrt(dx * dx + dy * dy), 1)
	a["x_m"] = int(d["x_m"]) + dx * 60 / l
	a["y_m"] = int(d["y_m"]) + dy * 60 / l
	sc["orders"] = [{"tick": 0, "type": BattleSim.ORDER_HALT, "unit": 0}]
	sc["ai_sides"] = []
	var b = Battle.new()
	b.custom_scenario = sc
	b.player_side = 0
	b.seed_value = p_seed
	b.dive = false
	root.add_child(b)
	await _frames(30)
	b._set_paused(true)
	var s = b.sim
	s.queue_order({"tick": s.tick + 1, "type": BattleSim.ORDER_ATTACK, "unit": 1, "target": 0})
	var latch := -1
	for i in 2500:
		s.step()
		if latch < 0 and s.street_forming(0):
			latch = s.tick
		if latch >= 0 and s.tick >= latch + after:
			break
	print("FSHOT latch at ", latch, " now ", s.tick, " forming ", s.street_forming(0))
	s.prev_x = s.pos_x.duplicate()
	s.prev_y = s.pos_y.duplicate()
	b._acc = 0.0
	b.selection.clear()
	b.selection.append(0)
	b.selected = 0
	b._selection_changed()
	b.overlay.marks_on = true
	b.camera.zoom = Vector2(zoom, zoom)
	b.overlay.zoom = zoom
	b._cam_to(Vector2(s.u_cx[0], s.u_cy[0]) / 1024.0 * Battle.PX_PER_M)
	b.camera.force_update_scroll()
	b.soldiers.upload()
	b.overlay.visible = true
	b.overlay.queue_redraw()
	b.hud.update_cards(s)
	await _frames(10)
	b.hud.update_cards(s)
	await _frames(4)
	root.get_texture().get_image().save_png("%sforming_marker.png" % out)
	print("FSHOT rlabel rect ", b.overlay.rlabel_rect, " row ", b.overlay.rlabel_row, " shift ", b.overlay.rlabel_shift, " anchor ", BoardView.to_board(b.overlay.to_px(s.u_cx[0], s.u_cy[0])))
	print("FSHOT marker_screen ", b.marker_screen(0), " enemy ", b.marker_screen(1))
	print("FSHOT marks_drawn ", b.overlay.marks_drawn, " overlay visible ", b.overlay.visible, " modulate ", b.overlay.modulate, " zoom ", b.overlay.zoom)
	print("FSHOT marks ", b.overlay.marks.marks_of(s, 0), " lines ", b.overlay.marks.lines_of(s, 0))
	quit(0)
