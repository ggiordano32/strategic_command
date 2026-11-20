extends SceneTree
## Pictures of a fortified field battle in the 3D view (the camp, a river crossing):
##   godot --path . --resolution 1280x720 -s tests/camp3d_shot.gd -- --out=DIR [--faction=england] [--river=-1|0|1] [--seed=9] [--zoom=2.2]
## --focus=all|camp|bridge|deck|ford|ditch|xy (--xy=X,Y metres) --fort=0|1. Saves DIR/camp_<faction>_r<river>_{all,<focus>}.png.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const CS := preload("res://game/custom/custom_setup.gd")
const CData := preload("res://campaign/cdata.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const UiScale := preload("res://game/ui_scale.gd")

var out := "/tmp"
var fkey := "england"
var river := -1
var seed_v := 9
var zoom := 2.2
var focus := "camp"
var xy := Vector2.ZERO
var fort := 1
var battle: Battle


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--faction="):
			fkey = a.get_slice("=", 1)
		elif a.begins_with("--river="):
			river = int(a.get_slice("=", 1))
		elif a.begins_with("--seed="):
			seed_v = int(a.get_slice("=", 1))
		elif a.begins_with("--focus="):
			focus = a.get_slice("=", 1)
		elif a.begins_with("--xy="):
			xy = Vector2(float(a.get_slice("=", 1).get_slice(",", 0)), float(a.get_slice("=", 1).get_slice(",", 1)))
		elif a.begins_with("--fort="):
			fort = int(a.get_slice("=", 1))
		elif a.begins_with("--zoom="):
			zoom = float(a.get_slice("=", 1))
	UiScale.load_settings()
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var west: bool = fkey in ["england", "brethren", "itza", "france", "dutch", "new_spain", "tierra_firme", "miskito"]
	CData.use_pack("west" if west else "rome")
	var st := CS.default_setup(seed_v)
	st["map"]["fortified"] = fort
	if river >= 0:
		st["map"]["river"] = river
	var bd := CS.build(st)
	battle = Battle.new()
	battle.custom_scenario = bd["scenario"]
	battle.seed_value = int(bd["seed"])
	var fi := CData.faction_index(fkey)
	var uf: Array = []
	for ud in bd["scenario"]["units"]:
		uf.append(fi if int(ud["side"]) == 1 else (0 if fi != 0 else 1))
	battle.unit_faction = uf
	battle.dive = false
	root.add_child(battle)
	await _f(40)
	battle._set_paused(true)
	battle.overlay.visible = false
	battle.hud.visible = false
	battle._fit_camera()
	await _f(6)
	var tag := "%s/camp_%s_r%d_" % [out, fkey, river]
	root.get_texture().get_image().save_png(tag + "all.png")
	var sim = battle.sim
	var c := Vector2.ZERO
	var rl: Dictionary = sim.map_info["river"] if sim.map_info.has("river") else {}
	if focus == "bridge" or focus == "ford":
		c = Vector2((int(rl["x0"]) + int(rl["x1"])) * 0.5, (int(rl["mouth"][0][1]) + int(rl["mouth"][1][1])) * 0.5)
	elif focus == "ditch":
		# a ditch's corner: the end of the first ditch piece
		for q in sim.n_eq:
			if sim.q_kind[q] == BattleSim.EQ_DITCH:
				var ang: float = sim.q_face[q] * TAU / 1024.0
				var along := Vector2(-sin(ang), cos(ang))
				c = Vector2(sim.q_x[q], sim.q_y[q]) / 1024.0 + along * float(sim.q_len[q]) / 2048.0
				break
	elif focus == "deck":
		# a unit marching over the bridge: one of the near bank's units ordered across, run until it is on the deck
		c = Vector2((int(rl["x0"]) + int(rl["x1"])) * 0.5, (int(rl["mouth"][0][1]) + int(rl["mouth"][1][1])) * 0.5)
		var ub := -1
		for u in sim.n_units:
			if sim.u_side[u] == 0 and sim.u_alive[u] > 20:
				ub = u
				break
		for k in 1100:
			sim.step()
		# (the unit's anchor is put on the deck and the men walk to their slots: a picture only)
		sim.u_ax[ub] = int(c.x * 1024.0)
		sim.u_ay[ub] = int((c.y - 6.0) * 1024.0)
		sim.u_minx[ub] = int((c.x - 3.0) * 1024.0)
		sim.u_maxx[ub] = int((c.x + 3.0) * 1024.0)
		sim.u_miny[ub] = int((c.y - 9.0) * 1024.0)
		sim.u_maxy[ub] = int((c.y + 12.0) * 1024.0)
		var base: int = sim.u_slot_base[ub]
		for s2 in sim.u_alive[ub]:
			var i: int = sim.slot_soldier[base + s2]
			var px := int((c.x + float(s2 % 3 - 1) * 1.5) * 1024.0)
			var py := int((c.y - 9.0 + float(s2 / 3) * 1.0) * 1024.0)
			sim.pos_x[i] = px
			sim.pos_y[i] = py
			sim.prev_x[i] = px
			sim.prev_y[i] = py
		battle._set_paused(false)
		await _f(8)
		battle._set_paused(true)
		await _f(4)
		print("DECK unit ", ub, " centre y ", float(sim.u_miny[ub] + sim.u_maxy[ub]) * 0.5 / 1024.0, " bridge y ", c.y, " tick ", sim.tick)
	elif focus == "xy":
		c = xy
	else:
		# the camp's middle: the mean of the fortified side's men
		var n := 0
		for u in sim.n_units:
			if sim.u_side[u] == 1 and sim.u_alive[u] > 0:
				c += Vector2(sim.u_minx[u] + sim.u_maxx[u], sim.u_miny[u] + sim.u_maxy[u]) / 2048.0
				n += 1
		c /= float(maxi(n, 1))
	battle.camera.zoom = Vector2(zoom, zoom)
	battle._cam_to(c * Battle.PX_PER_M)
	await _f(6)
	root.get_texture().get_image().save_png(tag + focus + ".png")
	print("SHOT done ", tag + focus)
	quit()
