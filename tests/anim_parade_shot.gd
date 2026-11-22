extends SceneTree
## A parade of every sprite set in the real 3D battle view (needs a window):
##   godot --path . -s tests/anim_parade_shot.gd -- --out=DIR [--cam=front|rear] [--size=1280x720] [--soldiers=gpu --quality=high]
## One block of men per sprite set (the first unit row that draws it, 12 men, fewer for beasts), standing in ranks facing south, 12
## blocks (4 x 3) a shot; DIR/parade_<cam>_<page>.png. Run it in this tree and in a copy of main to put the sheets side by side.
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const SpriteAtlas := preload("res://game/sprite_atlas.gd")

const COLS := 4
const ROWS := 3
const DX := 11.5
const DY := 10.0

var out := "user://"
var cam := "front"
var sub := false
var zoom := 0.0           # --z=: the zoom (default 3), with --sub each page is shot in four quarters
var size := Vector2i(1280, 720)
var b
var rows_of_set: Array = []    # [set, unit row]


func _initialize() -> void:
	load("res://game/figures3d.gd").force_off = true   # (checks the painted cards: the figures are the default since 2026-11-22)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1).trim_suffix("/") + "/"
		elif a.begins_with("--z="):
			zoom = float(a.get_slice("=", 1))
		elif a == "--sub":
			sub = true
		elif a.begins_with("--cam="):
			cam = a.get_slice("=", 1)
		elif a.begins_with("--size="):
			var v: String = a.get_slice("=", 1)
			size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


## The blocks by hand (the sim's deployment boxes would move them): ranks of 6 files facing south at each block's centre.
func _place() -> void:
	var sim = b.sim
	for u in sim.n_units:
		var pg: int = u / (COLS * ROWS)
		var k: int = u % (COLS * ROWS)
		var cx: float = 20.0 + (k % COLS) * DX
		var cy: float = 20.0 + pg * 50 + int(k / float(COLS)) * DY
		var ty: int = rows_of_set[u][1]
		var beast: bool = UT.stat(ty, "sprite_set") in [4, 9, 10, 11, 21, 22, 28, 34, 48]
		var sp := 3.2 if UT.stat(ty, "sprite_set") in [9, 10, 11] else (2.0 if beast else 1.2)
		var base: int = sim.u_slot_base[u]
		var n: int = sim.u_alive[u]
		var files := 5 if beast else 6
		for s in n:
			var i: int = sim.slot_soldier[base + s]
			var fx := float(s % files) - float(files - 1) * 0.5
			var ry := float(s / files)
			sim.pos_x[i] = int((cx + fx * sp) * 1024.0)
			sim.pos_y[i] = int((cy + ry * sp) * 1024.0)
			sim.prev_x[i] = sim.pos_x[i]
			sim.prev_y[i] = sim.pos_y[i]
			sim.facing[i] = 256
			sim.state[i] = 0
		sim.u_cx[u] = int(cx * 1024.0)
		sim.u_cy[u] = int(cy * 1024.0)


func _run() -> void:
	var phone := size.x < 1000 or size.y < 500
	UiScale._dpr_override = 3.0 if phone else 1.0
	UiScale._touch_override = 1 if phone else 0
	DisplayServer.window_set_size(size)
	root.size = size
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	var seen := {}
	for t in UT.TYPES.size():
		var s: int = UT.stat(t, "sprite_set")
		if s > 0 and not seen.has(s) and UT.stat(t, "cls") != UT.CLS_ART and not (SpriteAtlas.SETS[s - 1] in ["crew", "w_crew", "bolt_thrower", "stone_thrower", "scorpion", "cannon", "mortar", "naval_gun"]):
			seen[s] = true
			rows_of_set.append([s, t])
	rows_of_set.sort_custom(func(x, y): return x[0] < y[0])
	var pages := int(ceil(float(rows_of_set.size()) / float(COLS * ROWS)))
	var units: Array = []
	for i in rows_of_set.size():
		var pg := i / (COLS * ROWS)
		var k := i % (COLS * ROWS)
		var ty: int = rows_of_set[i][1]
		units.append(Scenarios.unit(i % 2, ty, mini(UT.size_of(ty), 10), int(20 + (k % COLS) * DX), int(20 + pg * 50 + int(k / float(COLS)) * DY), Scenarios.FACE_DOWN, 6))
	b = Battle.new()
	b.custom_scenario = {"width_m": 80, "height_m": 20 + pages * 50, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _f(8)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	_place()
	b.sim.tick = 1000
	b._acc = 0.0
	b.soldiers.upload()
	if cam == "rear":
		BoardView.set_view(BoardView.yaw + PI, BoardView.elev_deg)   # (the battle opens facing the player's side: half a turn on shows the men's backs)
	b._fit_camera()
	b._zoom_at(b.get_viewport_rect().size * 0.5, (zoom if zoom > 0.0 else (3.0 if not phone else 2.2)) / b.camera.zoom.x)
	await _f(4)
	for pg in pages:
		var cx := 20.0 + (COLS - 1) * DX * 0.5
		var cy := 20.0 + pg * 50 + (ROWS - 1) * DY * 0.5
		if sub:
			for q in 4:
				var ox := (-1.0 if q % 2 == 0 else 1.0) * DX * 0.85
				var oy := (-1.0 if q < 2 else 1.0) * DY * 0.75
				b._cam_to(Vector2(cx + ox, cy + oy) * Battle.PX_PER_M)
				await _f(3)
				root.get_texture().get_image().save_png(out + "parade_%s_%d_q%d.png" % [cam, pg, q])
			continue
		b._cam_to(Vector2(cx, cy) * Battle.PX_PER_M)
		await _f(3)
		root.get_texture().get_image().save_png(out + "parade_%s_%d.png" % [cam, pg])
	var names: Array = []
	for r in rows_of_set:
		names.append("%d %s (%s)" % [r[0], SpriteAtlas.SETS[r[0] - 1], UT.key_of(r[1])])
	print("PARADE ", ", ".join(names))
	quit(0)
