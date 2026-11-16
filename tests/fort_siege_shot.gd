extends SceneTree
## The siege equipment against a West fort's battered wall (the fort look: tests/fort3d_test.gd; windowed, view only; the siege3d shot's, on the Cartagena harbour fort (walls 1) with a full set of equipment; docs/design/art_pipeline.md "Siege equipment as
## models (as built, 2026-11-15)"): a walled town, the attackers' pieces put by hand before one wall (the sim is never stepped), as
## tests/oblique_siege_shot.gd places them:
##   godot --path . --resolution 1280x720 --script res://tests/fort_siege_shot.gd -- --out=FILE.png [--stage=planted|ground|carried|real]
##       [--yaw=DEG] [--tilt=DEG] [--zoom=Z] [--quality=high|low] [--no-siege3d]
## planted: a ladder set, poles and a tower planted on the wall; ground: the ram, a set and poles lying, mantlets, wrecks; carried:
## a set, a ram, a tower, a mantlet on the move with their bearers; real: a real siege deployment (the sim's own equipment).
const Battle := preload("res://game/battle.gd")
const CData := preload("res://campaign/cdata.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const CState := preload("res://campaign/cstate.gd")
const CTown := preload("res://campaign/ctown.gd")
const UT := preload("res://sim/unit_types.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const BoardView := preload("res://game/board_view.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const M := 1024

var battle: Battle
var A := {}
var out := "siege3d.png"
var stage := "planted"
var yaw := 0.0
var tilt := -1.0
var zoom := 3.0
var burn := false      # --burn: the tower and the ram alight (the overlay draws their flames over the models)
var shift := Vector2.ZERO   # the camera moved this many metres along the wall and out from it
var frame := 0
var focus := Vector2.ZERO
var _t := Vector2.RIGHT
var _o := Vector2.DOWN
var _m := Vector2.ZERO


func _initialize() -> void:
	BoardView.force = "3d"
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for a in OS.get_cmdline_user_args():
		var v := str(a).get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--stage="): stage = v
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--tilt="): tilt = float(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a == "--burn": burn = true
		elif a.begins_with("--shift="): shift = Vector2(float(v.get_slice(",", 0)), float(v.get_slice(",", 1)))
	A = {"pack": "west", "key": "cartagena", "walls": "1"}
	CData.use_pack("west")
	battle = Battle.new()
	battle.custom_scenario = _scn()
	battle.seed_value = 1
	root.add_child(battle)


func _scn() -> Dictionary:
	var pack: String = A.get("pack", "west")
	var key: String = A.get("key", "cartagena")
	CData.use_pack(pack)
	var st := CState.new_campaign("shot", 5, [], {}, [], pack)
	var r := CData.region_index(key)
	var level := int(A.get("level", 2))
	var walls := int(A.get("walls", 2))
	st["regions"][r]["level"] = level
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = walls
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, walls])
	if A.has("owner"):
		st["regions"][r]["owner"] = CData.faction_index(str(A["owner"]))
	if A.has("haven"):
		st["fleets"] = []
	var city := CBattle_city(st, r)
	var cseed := 0
	for ch in key.to_utf8_buffer():
		cseed = (cseed * 31 + int(ch)) % 100000
	var rd: Dictionary = CData.REGIONS[r]
	var terr := {"kind": int(rd["terrain"]), "seed": cseed * 7 + 3, "forest": int(rd["forest"]) / 2, "ground": int(rd["ground"])}
	city["seed"] = cseed
	var att: Array = []
	var dfn: Array = []
	if pack == "west":
		for e in Scenarios.WEST_ATT:
			att.append([UT.index_of(str(e[0])), int(e[1]) / 4])
		dfn = att.duplicate(true)
	else:
		for ty in Scenarios.SIEGE_GARRISON:
			dfn.append([ty, 20])
		for e in Scenarios.SIEGE_ARMY:
			att.append([int(e[0]), 20])
	if A.has("old"):
		city.erase("tp")
	print("CITY kind=", (city.get("tp", {}) as Dictionary).get("kind", "none"), " founder=", city.get("founder"), " plan=", city.get("plan"), " walls=", city.get("walls"), " west=", city.get("west"), " owner=", city.get("owner"))
	var res := Scenarios.settlement(city, terr, att, dfn, 1, [0, 1], {"ladders": 2, "ram": 1, "towers": 1, "poles": 1, "mantlets": 2})
	return res["scenario"]
func CBattle_city(st: Dictionary, r: int) -> Dictionary:
	var CB := load("res://campaign/cbattle.gd")
	return CB.city_dict(st, r)

func _south_stretch() -> int:
	var sim = battle.sim
	var best := -1
	var bl := 0
	for sg in sim.ws_dir.size():
		var l := 1000 - absi(int(sim.ws_dir[sg]) - 256)
		if l > bl:
			bl = l
			best = sg
	return best


func _at(a: float, b: float) -> Vector2i:
	var v := _m + (_t * a + _o * b) * M
	return Vector2i(int(v.x), int(v.y))


## A planted piece's foot below walkway point `a` m along stretch sg's middle: the sim's own (BattleSim.ladder_foot), a metre outside the wall.
func _foot(sg: int, a: float) -> Vector2i:
	var w := _at(a, 0)
	var lf: Vector3i = BattleSim.ladder_foot(battle.sim, sg, w.x, w.y)
	return Vector2i(lf.x, lf.y)


func _put(q: int, st: int, x: int, y: int, face := 0) -> void:
	var sim = battle.sim
	sim.q_state[q] = st
	sim.q_unit[q] = -1
	sim.q_x[q] = x
	sim.q_y[q] = y
	sim.q_face[q] = face


func _arrange() -> void:
	var sim = battle.sim
	var sg := _south_stretch()
	var mx: int = (sim.ws_x0[sg] + sim.ws_x1[sg]) / 2
	var my: int = (sim.ws_y0[sg] + sim.ws_y1[sg]) / 2
	var dir: int = sim.ws_dir[sg]
	_m = Vector2(mx, my)
	_t = Vector2(sim.ws_x1[sg] - sim.ws_x0[sg], sim.ws_y1[sg] - sim.ws_y0[sg]).normalized()
	_o = Vector2(cos(dir * TAU / 1024.0), sin(dir * TAU / 1024.0))
	var ladders: Array = []
	var poles := -1
	var ram := -1
	var tower := -1
	var mants: Array = []
	for q in sim.n_eq:
		match sim.q_kind[q]:
			BattleSim.EQ_LADDERS: ladders.append(q)
			BattleSim.EQ_POLES: poles = q
			BattleSim.EQ_RAM: ram = q
			BattleSim.EQ_TOWER: tower = q
			BattleSim.EQ_MANTLET: mants.append(q)
	var far := _at(0, 90)
	for q in [ram] + ladders + mants + [poles, tower]:
		if q >= 0:
			_put(q, BattleSim.Q_GROUND, far.x, far.y)
	var fp := _foot(sg, 0)
	print("wall_t ", sim.wall_t / 1024.0, " wall_h ", sim.wall_h / 1024.0, " foot out from ws line ", (Vector2(fp) - _m).dot(_o) / 1024.0)
	var face := int(_o.angle() * 1024.0 / TAU)
	focus = Vector2(_at(shift.x, shift.y - 2.0)) / M * Battle.PX_PER_M
	if stage == "planted":
		if not ladders.is_empty():
			var f1 := _foot(sg, -12)
			_put(ladders[0], BattleSim.Q_PLANTED, f1.x, f1.y)
			sim.q_seg[ladders[0]] = sg
		if poles >= 0:
			var f2 := _foot(sg, 0)
			_put(poles, BattleSim.Q_PLANTED, f2.x, f2.y)
			sim.q_seg[poles] = sg
		if tower >= 0:
			var f3 := _foot(sg, 13)
			_put(tower, BattleSim.Q_PLANTED, f3.x, f3.y)
			sim.q_seg[tower] = sg
	elif stage == "ground":
		var fa := _at(-16, 18)
		_put(ladders[1], BattleSim.Q_GROUND, fa.x, fa.y, 100)
		fa = _at(-8, 18)
		_put(poles, BattleSim.Q_GROUND, fa.x, fa.y, 180)
		fa = _at(2, 12)
		_put(ram, BattleSim.Q_GROUND, fa.x, fa.y, face)
		for i in mants.size():
			sim.q_len[mants[i]] = (6 + 4 * i) * M
			fa = _at(12 + 9 * i, 14)
			_put(mants[i], BattleSim.Q_GROUND, fa.x, fa.y, face + 1024)
		fa = _at(-30, 12)
		_put(ladders[0], BattleSim.Q_WRECKED, fa.x, fa.y, 0)
		fa = _at(30, 14)
		_put(tower, BattleSim.Q_WRECKED, fa.x, fa.y, 0)
	elif stage == "carried":
		var fa := _at(-10, 12)
		for q in [ladders[0], ram, mants[0]]:
			_put(q, BattleSim.Q_CARRIED, fa.x, fa.y)
			sim.q_unit[q] = 0
			fa = _at(2 if q == ladders[0] else 14, 12)
		sim.q_len[mants[0]] = 6 * M
		sim.u_face[0] = face + 1024 - 256
		fa = _at(-2, 24)
		_put(tower, BattleSim.Q_CARRIED, fa.x, fa.y)
		sim.q_unit[tower] = 0
		fa = _at(14, 6)
		_put(ladders[1], BattleSim.Q_WRECKED, fa.x, fa.y)
		fa = _at(24, 12)
		_put(poles, BattleSim.Q_WRECKED, fa.x, fa.y)
		fa = _at(24, 4)
		_put(mants[1], BattleSim.Q_WRECKED, fa.x, fa.y)
	if burn:
		sim.fire_on = 1
		for q in [tower, ram]:
			sim.q_burn[q] = 100
	print("n_eq ", sim.n_eq, " same sim ", battle.view3d.sim == sim, " ang ", battle.overlay._gear_angle(0))
	if battle.view3d.siege != null:
		battle.view3d.siege.invalidate()
	battle.view3d.refresh_kit(true)


func _view() -> void:
	BoardView.set_view(deg_to_rad(yaw), tilt if tilt > 0.0 else BoardView.elev_deg)
	battle.camera.zoom = Vector2.ONE * zoom
	battle._cam_to(focus)
	battle.camera.force_update_scroll()
	battle.overlay.queue_redraw()


func _process(_d: float) -> bool:
	frame += 1
	if frame == 20:
		if not battle.paused:
			battle._toggle_pause()
		battle.hud.visible = false
		if stage != "real":
			_arrange()
		else:
			_real()
		_view()
	elif frame == 40:
		_view()
	elif frame == 60:
		root.get_texture().get_image().save_png(out)
		print("saved ", out, " siege3d ", battle.view3d.siege != null)
		if battle.view3d.siege != null:
			print("counts ", battle.view3d.siege.counts, " updates ", battle.view3d.siege.updates)
			for id in battle.view3d.siege.mmis:
				var mm: MultiMesh = battle.view3d.siege.mmis[id].multimesh
				if mm.instance_count > 0:
					print(id, " ", mm.get_instance_transform(0).origin)
		BoardView.force = ""
		quit(0)
	return false


## A real deployment: the camera on the attackers' equipment (the first piece of a non-field kind).
func _real() -> void:
	var sim = battle.sim
	var c := Vector2.ZERO
	var n := 0
	for q in sim.n_eq:
		if BattleSim.EQ_FW[sim.q_kind[q]] == 0:
			c += Vector2(sim.q_x[q], sim.q_y[q])
			n += 1
	if n > 0:
		focus = c / float(n) / M * Battle.PX_PER_M
	print("real: ", n, " pieces")
