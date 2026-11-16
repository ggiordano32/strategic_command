extends SceneTree
## Stills of the full-screen chip over a battle's deployment phase and of the controls sheet with its button:
##   godot --path . --resolution 1182x545 -s tests/fullscreen_offer_shot.gd -- --shots=DIR
const Battle := preload("res://game/battle.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
const UiScale := preload("res://game/ui_scale.gd")
var b

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="): shots = a.get_slice("=", 1)
	Kit.anim_override = 0
	UiScale._dpr_override = 2.0
	UiScale._touch_override = 1
	DisplayServer.window_set_size(Vector2i(1182, 545))
	root.size = Vector2i(1182, 545)
	await _frames(6)
	UiScale.apply(root)
	await _frames(4)
	var sc := {"width_m": 300, "height_m": 300, "ai_sides": [1], "orders": [], "units": [
		Scenarios.unit(0, 0, 100, 150, 270, Scenarios.FACE_UP),
		Scenarios.unit(1, 0, 100, 150, 60, Scenarios.FACE_DOWN)], "terrain": {"kind": 0}, "deploy_time": 600}
	b = Battle.new()
	b.custom_scenario = sc
	b.player_side = 0
	b.seed_value = 5
	root.add_child(b)
	await _frames(8)
	b._set_paused(true)
	var fo = root.get_node("FullscreenOffer")
	fo.update(true, false, 1.0e9)
	fo.update(false, true, 1.0e9)
	fo.update(false, false, 1.0e9, true)
	await _frames(4)
	print("chip shown ", fo.is_shown(), " rect ", fo._chip.get_global_rect(), " top bar ", b.hud.top_height(), " vp ", root.get_visible_rect().size)
	DirAccess.make_dir_recursive_absolute(shots)
	root.get_texture().get_image().save_png("%s/chip_battle_1182x545.png" % shots)
	fo._dismiss()
	b._open_controls()
	await _frames(4)
	var sc2 = b.hud.controls.find_child("controls_fullscreen", true, false)
	print("controls button ", sc2)
	var p: Node = sc2
	while p != null and not (p is ScrollContainer):
		p = p.get_parent()
	if p != null:
		await _frames(2)
		(p as ScrollContainer).ensure_control_visible(sc2)
	await _frames(4)
	root.get_texture().get_image().save_png("%s/controls_fullscreen_1182x545.png" % shots)
	quit(0)
