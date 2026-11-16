extends SceneTree
## Picking up siege equipment in the battle screen (view only; docs/design/siege_and_towns.md "Picking up equipment: shapes
## and badges"), headless:
##   godot --headless --script res://tests/equip_pick_test.gd
## A siege with ladders, poles, a ram, a tower and two mantlets, the player's foot unit selected (a touch phone's marker
## sizes), in the deployment and in the battle, in the top view and in the 3D view:
##  (a) a tap on a mantlet's END takes it (the centre-only rule missed it);
##  (b) a tap inside a mantlet's own shape with a friendly unit's body under the finger takes it, and a tap on that
##      unit's marker still selects the unit (top view, the battle);
##  (c) badges stand only over pieces the selection may take, vanish with an empty or a cavalry-only selection and over
##      the enemy's, carried or wrecked pieces, and a tap on a badge takes the piece;
##  (e) 3D: a tap on the upper part of a standing mantlet takes it.
## Orders are read off the sim's pending list (nothing is stepped).

const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const BoardView := preload("res://game/board_view.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UiScale := preload("res://game/ui_scale.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const Overlay := preload("res://game/overlay.gd")

var battle: Battle
var ok := true


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	Input.use_accumulated_input = false
	UiScale.load_settings()
	UiScale._touch_override = 1
	ConfirmOrders.force = "off"
	_run.call_deferred()


func _open(view: String, deploy: bool) -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	BoardView.force = view
	var sc := Scenarios.siege_test(3, 2, 2, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_RING, 0,
		{"ladders": 2, "ram": 1, "towers": 1, "poles": 1, "mantlets": 2})
	if deploy:
		sc["deploy_time"] = 600
	battle = Battle.new()
	battle.custom_scenario = sc
	battle.seed_value = 1
	battle.dive = false
	root.add_child(battle)
	await _f(8)
	battle._set_paused(true)
	battle.camera.zoom = Vector2.ONE * (2.5 if view == "top" else 1.6)
	var sim = battle.sim
	var c := Vector2.ZERO
	for q in sim.n_eq:
		c += Vector2(sim.q_x[q], sim.q_y[q])
	c /= float(sim.n_eq) * 1024.0
	battle._cam_to(c * Battle.PX_PER_M)
	battle.camera.force_update_scroll()
	await _f(3)


func _scr_board(b: Vector2) -> Vector2:
	return battle.get_canvas_transform() * b


func _scr_w(wpx: Vector2, h := 0.0) -> Vector2:
	return _scr_board(BoardView.to_board(wpx, h))


func _qpx(q: int) -> Vector2:
	return Vector2(battle.sim.q_x[q], battle.sim.q_y[q]) / 1024.0 * Battle.PX_PER_M


func _tap(s: Vector2) -> void:
	battle._last_tap_time = -10.0
	battle._tap(s, false)


func _picks(q: int) -> int:
	var n := 0
	for o in battle.sim.pending_orders:
		if int(o["type"]) == BattleSim.ORDER_PICKUP and int(o.get("equip", -1)) == q:
			n += 1
	return n


func _cnt(k: String) -> int:
	return int(battle._input_counts.get(k, 0))


func _mantlets() -> Array:
	var out := []
	for q in battle.sim.n_eq:
		if battle.sim.q_kind[q] == BattleSim.EQ_MANTLET:
			out.append(q)
	return out


## A foot unit of the player's that may take piece q now, or -1.
func _taker(q: int) -> int:
	var sim = battle.sim
	for u in sim.n_units:
		if sim.u_side[u] == battle.player_side and sim.u_state[u] == BattleSim.U_READY \
				and BattleSim.pickup_refusal(sim, u, q) == "":
			return u
	return -1


func _select_only(u: int) -> void:
	battle._select(-1)
	if u >= 0:
		battle._select(u)
	battle._sync_badges(true)


func _end_point_px(q: int) -> Vector2:
	var sim = battle.sim
	var a: float = sim.q_face[q] * TAU / 1024.0
	var side := Vector2(-sin(a), cos(a))
	var hw := float(sim.q_len[q]) / 1024.0 / 2.0 - 0.6
	return _qpx(q) + side * hw * Battle.PX_PER_M


func _run_case(view: String, deploy: bool) -> void:
	var tag := "[%s %s] " % [view, "deploy" if deploy else "battle"]
	await _open(view, deploy)
	var sim = battle.sim
	_check(sim.phase == (BattleSim.PHASE_DEPLOY if deploy else BattleSim.PHASE_BATTLE), tag + "phase")
	var ms := _mantlets()
	var qm := -1
	var um := -1
	for q in ms:
		um = _taker(q)
		if um >= 0:
			qm = q
			break
	_check(qm >= 0, tag + "a mantlet some foot unit may take")
	if qm < 0:
		return
	# (c) badges follow the selection
	_select_only(-1)
	_check(battle.overlay.equip_badges.is_empty(), tag + "no badge with an empty selection")
	var cav := -1
	for u in sim.n_units:
		if sim.u_side[u] == battle.player_side and sim.u_cls[u] == 3:
			cav = u
			break
	if cav >= 0:
		_select_only(cav)
		_check(battle.overlay.equip_badges.is_empty(), tag + "no badge with only cavalry selected")
	_select_only(um)
	var bp: PackedInt32Array = battle.overlay.equip_badges
	_check(bp.has(qm), tag + "a badge over the mantlet the selection may take")
	var wrong := 0
	for q in bp:
		if BattleSim.pickup_refusal(sim, um, q) != "":
			wrong += 1
	for q in sim.n_eq:
		if BattleSim.pickup_refusal(sim, um, q) == "" and sim.q_state[q] == BattleSim.Q_GROUND and not bp.has(q):
			wrong += 1
	_check(wrong == 0, tag + "badges are exactly the takeable pieces on the ground (%d pieces)" % bp.size())
	# a carried, a wrecked and an enemy's piece show none
	var save_state: int = sim.q_state[qm]
	sim.q_state[qm] = BattleSim.Q_CARRIED
	_check(not battle._badge_pieces().has(qm), tag + "no badge on a carried piece")
	sim.q_state[qm] = BattleSim.Q_WRECKED
	_check(not battle._badge_pieces().has(qm), tag + "no badge on a wrecked piece")
	sim.q_state[qm] = save_state
	var lad := -1
	for q in sim.n_eq:
		if sim.q_kind[q] == BattleSim.EQ_LADDERS and bp.has(q):
			lad = q
			break
	if lad >= 0:
		sim.q_side[lad] = 1 - battle.player_side
		_check(not battle._badge_pieces().has(lad), tag + "no badge on the enemy's ladders")
		sim.q_side[lad] = battle.player_side
	# a badge tap takes the piece
	sim.pending_orders.clear()
	var mr := maxf(Overlay.MARKER_MIN_R, Overlay.MARKER_SCREEN_R / battle.camera.zoom.x)
	var bb: Vector2 = battle.overlay.equip_badge_board(qm, mr)
	var c0 := _cnt("equip_badge_tap")
	_tap(_scr_board(bb))
	_check(_picks(qm) == 1 and _cnt("equip_badge_tap") == c0 + 1, tag + "a tap on the badge takes the mantlet")
	_check(battle.selection.has(um), tag + "the selection is kept")
	# (a) the end of the line
	sim.pending_orders.clear()
	_select_only(um)
	var endp := _end_point_px(qm)
	_check(battle._equip_at(endp) == qm, tag + "the mantlet's end is on the piece")
	var c1 := _cnt("equip_shape_tap")
	_tap(_scr_w(endp, 0.0 if view == "top" else 0.0))
	_check(_picks(qm) == 1 and _cnt("equip_shape_tap") == c1 + 1, tag + "a tap on the mantlet's end takes it")
	# nothing selected: nothing happens
	sim.pending_orders.clear()
	_select_only(-1)
	_tap(_scr_w(_qpx(qm)))
	_check(_picks(qm) == 0, tag + "nothing selected: a tap on a piece gives no order")
	# (b) a friendly unit's body under the finger (the battle, top view)
	if view == "top" and not deploy:
		var nb := -1
		for u in sim.n_units:
			if u != um and sim.u_side[u] == battle.player_side and sim.u_state[u] == BattleSim.U_READY and sim.u_cls[u] != 3:
				nb = u
				break
		_select_only(um)
		var mrw := maxf(Overlay.MARKER_MIN_R, Overlay.MARKER_SCREEN_R / battle.camera.zoom.x)
		var mb: Vector2 = battle.marker_board(nb, mrw)
		var rt := float(battle._tight_marker_r()) / 1024.0 * Battle.PX_PER_M
		var rl := float(battle._marker_hit_r()) / 1024.0 * Battle.PX_PER_M
		var dist := (rt + rl) * 0.5
		sim.q_x[qm] = int(mb.x / Battle.PX_PER_M * 1024.0)
		sim.q_y[qm] = int((mb.y + dist) / Battle.PX_PER_M * 1024.0)
		sim.q_face[qm] = 768
		sim.pending_orders.clear()
		var o0 := _cnt("equip_over_unit")
		_check(battle._marker_unit(Vector2(mb.x, mb.y + dist), battle._tight_marker_r()) < 0 \
			and battle._marker_unit(Vector2(mb.x, mb.y + dist), battle._marker_hit_r()) == nb,
			tag + "set-up: the tap is on a neighbour's loose marker circle, not its tight one")
		_tap(_scr_w(Vector2(mb.x, mb.y + dist)))
		_check(_picks(qm) == 1, tag + "a tap in the mantlet's shape beside a friendly marker takes it")
		_check(_cnt("equip_over_unit") == o0 + 1, tag + "equip_over_unit counted")
		_select_only(um)
		_tap(battle.marker_screen(nb))
		_check(battle.selected == nb, tag + "a tap on that unit's marker still selects it")
	# (e) 3D: the upper part of a standing mantlet
	if view == "3d":
		sim.pending_orders.clear()
		_select_only(um)
		# (a point on the standing planks that is on no unit's marker and no badge: a marker tap selects, as ever)
		var top := Vector2.ZERO
		var found := false
		var ang: float = sim.q_face[qm] * TAU / 1024.0
		var sidev := Vector2(-sin(ang), cos(ang))
		var hw := float(sim.q_len[qm]) / 1024.0 / 2.0
		for ti in range(-9, 10):
			for hh in [1.5, 1.2, 0.9]:
				var wp := _qpx(qm) + sidev * hw * 0.1 * ti * Battle.PX_PER_M
				var sp := _scr_w(wp, hh)
				var gw0: Vector2 = battle._screen_to_world(sp)
				if not found and battle._marker_unit(gw0, battle._marker_hit_r()) < 0 and battle._equip_badge_at(gw0) < 0 \
						and gw0.distance_to(_qpx(qm)) > 1.2 * Battle.PX_PER_M:
					top = sp
					found = true
		_check(found, tag + "a free point on the standing planks")
		var below := _scr_w(_qpx(qm), 0.0)
		_check(true, tag + "(planks %.0f px tall on the screen)" % _scr_w(_qpx(qm), 1.9).distance_to(below))
		var sq: int = battle._equip_shape_at(battle._screen_to_world(top), false, true)
		_check(sq == qm, tag + "the standing mantlet's upper part is inside its shape")
		var c2 := _cnt("equip_shape_tap") + _cnt("equip_badge_tap")
		_tap(top)
		_check(_picks(qm) == 1 and _cnt("equip_shape_tap") + _cnt("equip_badge_tap") == c2 + 1,
			tag + "a tap on the upper part of a standing mantlet takes it")
		# the tap's ground point is not on the piece: the old centre rule misses it
		var gw: Vector2 = battle._screen_to_world(top)
		_check(gw.distance_to(_qpx(qm)) > 2.0 * Battle.PX_PER_M, tag + "(its ground point is %.1f m behind the piece)" % (gw.distance_to(_qpx(qm)) / Battle.PX_PER_M))


func _run() -> void:
	await _f(3)
	for view in ["top", "3d"]:
		for deploy in [true, false]:
			await _run_case(view, deploy)
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
