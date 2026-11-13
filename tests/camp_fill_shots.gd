extends SceneTree
## Shots of a fortified camp from the default battle camera and low at one gate (the camp's placement pass):
##   godot --path . --script res://tests/camp_fill_shots.gd -- --fort=rome --out=PNG [--gate=N] [--low-angle] [--size=1280x720] [--quality=high|low]
## A custom battle with side 1 fortified (its army that faction's: the camp's theme); --gate aims at opening N (--low-angle: tilt 18,
## zoomed on it), otherwise the default fit. Prints the camp's counts by kind as one "CAMPFILL {...}" line.
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const CData := preload("res://campaign/cdata.gd")
const CS := preload("res://game/custom/custom_setup.gd")

var out := ""
var fort := "rome"
var gate := -1
var low_angle := false
var size := Vector2i(1280, 720)
var seed_v := 7


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--fort="): fort = v
		elif a.begins_with("--gate="): gate = int(v)
		elif a == "--low-angle": low_angle = true
		elif a.begins_with("--seed="): seed_v = int(v)
		elif a.begins_with("--size="): size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var phone := size.x < 1000 or size.y < 500
	UiScale._dpr_override = 3.0 if phone else 1.0
	UiScale._touch_override = 1 if phone else 0
	DisplayServer.window_set_size(size)
	root.size = size
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	var west := fort in ["new_spain", "tierra_firme", "england", "france", "dutch", "brethren", "itza", "miskito"]
	CData.use_pack("west" if west else "rome")
	var st := CS.default_setup(seed_v)
	st["map"]["fortified"] = 1
	var bd := CS.build(st)
	var b = Battle.new()
	b.custom_scenario = bd["scenario"]
	b.seed_value = int(bd["seed"])
	var fi := CData.faction_index(fort)
	var uf: Array = []
	for ud in bd["scenario"]["units"]:
		uf.append(fi if int(ud["side"]) == 1 else (0 if fi != 0 else 1))
	b.unit_faction = uf
	b.dive = false
	root.add_child(b)
	await _f(6)
	b._set_paused(true)
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._view_tick()
	b._fit_camera()
	var c = b.view3d.camp
	if c != null:
		print("CAMPFILL ", JSON.stringify({"fort": fort, "theme": c.theme_key, "n": c.items.size(), "gaps": c.gaps.size(), "counts": c.counts}))
	if gate >= 0 and c != null and gate < c.gaps.size():
		var g: Dictionary = c.gaps[gate]
		var inward: Vector2 = -(g["f"] as Vector2)
		var focus: Vector2 = (g["mid"] as Vector2) + inward * 8.0
		if low_angle:
			BoardView.set_view(atan2(-inward.y, -inward.x) - PI / 2.0 + PI, 25.0)
		b._cam_to(focus * Battle.PX_PER_M)
		var cc := b.get_viewport_rect().size * 0.5
		b._zoom_at(cc, (4.0 if low_angle else 2.4) / b.camera.zoom.x)
	b.hud.visible = false
	await _f(20)
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)
