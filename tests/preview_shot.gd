extends SceneTree
## The order preview's per-man marker dots (docs/design/ui.md "Marker dots"): a flat field with four lines selected and a
## line dragged out, shot once per marker style and zoom (windowed):
##   godot --path . --resolution 1280x720 -s tests/preview_shot.gd -- --out=DIR [--land=snow|green|arid]
##       [--styles=0,1,2] [--zooms=3,1.2] [--tag=NAME] [--ghost] [--wall]
## Files DIR/NAME_<ground>_s<style>_z<zoom>.png. --ghost: the placement ghost (Confirm orders) instead of the drag.
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UT := preload("res://sim/unit_types.gd")
const Overlay := preload("res://game/overlay.gd")
var battle: Battle
var out := "user://shots"
var ground := "green"
var styles: Array = [0, 1, 2]
var zooms: Array = [3.0, 1.2]
var tag := "prev"
var frame := 0
var job := 0
var jobs: Array = []
var focus := Vector2.ZERO
var bench := false
var ghost := false
var n_units := 6
var bench_i := 0
var bench_t0 := 0
var bench_styles: Array = [-2, 0, 1, 2]   # (-2: no preview at all)


func _initialize() -> void:
	BoardView.force = "oblique"
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--land="): ground = v
		elif a.begins_with("--styles="):
			styles = []
			for t in v.split(","): styles.append(int(t))
		elif a.begins_with("--zooms="):
			zooms = []
			for t in v.split(","): zooms.append(float(t))
		elif a.begins_with("--tag="): tag = v
		elif a == "--bench": bench = true
		elif a == "--ghost": ghost = true
		elif a.begins_with("--units="): n_units = int(v)
	var pal := MapGen.PAL_GREEN
	if ground == "arid": pal = MapGen.PAL_ARID
	var ty := UT.index_of("musketeers")
	var units: Array = []
	for k in n_units:
		units.append(Scenarios.unit(0, ty, 120, 20 + k * 260 / n_units, 200, 768))
	units.append(Scenarios.unit(1, ty, 60, 150, 40, 256))
	var sc := Scenarios._test(units, [])
	sc["terrain"] = {"kind": Terrain.K_FLAT, "seed": 24, "forest": 0, "ground": pal}
	if ground == "snow":
		sc["weather"] = "snowcover"
	battle = Battle.new()
	battle.custom_scenario = sc
	battle.seed_value = 7
	battle.ground = pal
	root.add_child(battle)


func _process(_d: float) -> bool:
	frame += 1
	var ov = battle.overlay
	if frame == 5:
		battle.paused = true
		battle.hud.visible = false
		if battle.dive_t >= 0.0:
			battle.dive_finish()
	if frame == 30:
		battle._select(0)
		for u in range(1, n_units):
			ov.selected_units.append(u)
		var c := Vector2(150, 160) * Battle.PX_PER_M
		ov.preview_on = true
		ov.preview_ok = true
		ov.preview_clamped = (tag == "clamp")
		ov.preview_a = c - Vector2(70, 0) * Battle.PX_PER_M
		ov.preview_b = c + Vector2(70, 0) * Battle.PX_PER_M
		if ghost:
			ov.preview_on = false
			ov.place_on = true
			ov.place_kind = "line"
			ov.place_layout = ov.preview_group()
		focus = c
		battle.soldiers.upload()
		battle.soldiers.set_alpha(1.0)
		battle._view_tick()
		for st in styles:
			for z in zooms:
				jobs.append([st, z])
	if frame > 30 and bench:
		# cost: the mean frame time of 200 frames per style, the preview line spanning the selection, close zoom
		var k := (frame - 31) / 220
		if k >= bench_styles.size():
			quit(0)
			return false
		var bs: int = bench_styles[k]
		ov.preview_on = bs != -2
		Overlay.marker_style = maxi(bs, 0)
		battle.camera.zoom = Vector2.ONE * 2.0
		battle._cam_to(focus)
		battle.camera.force_update_scroll()
		ov.queue_redraw()
		var sub := (frame - 31) % 220
		if sub == 20:
			bench_t0 = Time.get_ticks_usec()
		elif sub == 219:
			print("BENCH style ", bs, " ms/frame ", snappedf((Time.get_ticks_usec() - bench_t0) / 200000.0, 0.01), " dots ", n_units * 120)
		return false
	if frame > 30:
		if job >= jobs.size():
			BoardView.force = ""
			quit(0)
			return false
		var j: Array = jobs[job]
		Overlay.marker_style = j[0]
		battle.camera.zoom = Vector2.ONE * float(j[1])
		battle._cam_to(focus + Vector2(0, 0))
		battle.camera.force_update_scroll()
		ov.queue_redraw()
		var sub := (frame - 31) % 8
		if sub == 7:
			DirAccess.make_dir_recursive_absolute(out)
			var f := "%s/%s_%s_s%d_z%s.png" % [out, tag, ground, j[0], str(j[1])]
			root.get_texture().get_image().save_png(f)
			print("saved ", f)
			job += 1
	return false
