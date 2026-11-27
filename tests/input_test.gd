extends SceneTree
## Scripted input test: feeds synthetic touch events through Godot's input
## pipeline into the battle view and checks the orders that reach the sim.
##   godot --script res://tests/input_test.gd        (needs a window)
## (Add --write-movie to capture frames.)
## Covers: select, drag line, attack, double-tap run, pinch, cards, orders
## overlay, group buttons, "+ Add" multi-select by cards, group move keeping
## relative positions, group line-up by drag, fire / skirmish / withdraw /
## withdraw-army buttons, and the paused-order preview hand-over for each;
## artillery (battle_2000): Missile group includes batteries, battery card,
## Deploy button (pack up while paused, preview, hand-over, packing starts),
## shoot order on a tapped enemy, Run / Skirmish hidden for batteries;
## terrain (menu): the Terrain button cycles the ground for the battles, a
## battle starts on the chosen terrain, and Replay restarts the last battle
## with the same seed and ground.
## Card strip reordering: a mouse drag of a card moves it (the display
## order only: no order, no sim change, the click still selects), All
## selects in the display order, a touch long press lifts a card and a
## drag moves it, a quick touch drag moves nothing, the order survives the
## unit book and the controls page.
## Exits 0 on success, 1 on failure.

const Controls := preload("res://game/controls.gd")
const AbilityChip := preload("res://game/ability_chip.gd")
const Battle := preload("res://game/battle.gd")
const Hud := preload("res://game/hud.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const UT := preload("res://sim/unit_types.gd")
const Overlay := preload("res://game/overlay.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UiScale := preload("res://game/ui_scale.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const TrayLayer := preload("res://game/tray_layer.gd")

var battle: Battle
var frame := 0
var failures := 0
var steps: Array[Callable] = []
var wait := 0

# Player units of the skirmish scenario, found by type.
var u_inf := -1     # heavy swords
var u_pike := -1
var u_arch := -1
var _lpc_pos := Vector2.ZERO
var _lpc_t0 := 0
var _chip_fire_before := 0
var _chip_orders_before := 0
var u_cav := -1
var u_enemy := -1


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":   # (the one way every window-only test says so: tools/run_tests.sh counts it as skipped)
		print("SKIP: needs a window")
		quit(0)
		return
	Input.use_accumulated_input = false
	# Unfocused windows can stall on vsync (Wayland); the test needs real
	# frame timing for double taps.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# The taps are placed for UI size M: pin it without saving, whatever user://settings.cfg holds (a menu_test run that
	# died before restoring the size once left S there and the waypoint taps landed off their marks).
	UiScale.load_settings()
	UiScale.size_idx = 1
	ConfirmOrders.force = "off"   # (the steps below are the direct-order rules; the placement tool's own steps turn it on)
	battle = Battle.new()
	battle.scenario_id = "skirmish"
	battle.seed_value = 7
	root.add_child(battle)
	steps = [
		_step_find_units,
		_step_pause,
		_step_tap_select,
		_step_check_selected,
		_step_drag_line_begin,
		_step_drag_line_move,
		_step_drag_line_end,
		_step_check_line_order,
		_step_tap_enemy,
		_step_check_attack,
		_step_double_tap_ground_1,
		_step_double_tap_ground_2,
		_step_check_run_move,
		_step_pinch_begin,
		_step_pinch_move,
		_step_pinch_end,
		_step_check_pinch,
		_step_select_for_two,
		_step_two_pan_begin,
		_step_two_pan_move,
		_step_two_pan_end,
		_step_check_two_pan_keeps,
		_step_hud_pan_begin,
		_step_hud_pan_move,
		_step_hud_pan_end,
		_step_check_hud_pan,
		_step_after_pan_tap,
		_step_check_after_pan_tap,
		_step_two_tap,
		_step_check_two_tap,
		_step_tap_card,
		_step_check_card,
		_step_tap_orders_toggle,
		_step_check_orders_on,
		_step_tap_orders_toggle,
		_step_check_orders_off,
		_step_center_camera,
		_step_paused_move_1,
		_step_paused_check_1,
		_step_paused_move_2,
		_step_paused_check_2,
		_step_unpause,
		_step_check_handover,
		# Unit book.
		_step_book_open_running,
		_step_check_book_open_running,
		_step_book_next,
		_step_check_book_next,
		_step_book_close,
		_step_check_book_closed_running,
		_step_book_open_paused,
		_step_book_close,
		_step_check_book_closed_paused,
		_step_long_press_down,
		_step_long_press_wait,
		_step_long_press_up,
		_step_check_long_press,
		_step_book_close,
		_step_tap_card_after_book,
		_step_check_tap_card_after_book,
		_step_right_click_card,
		_step_check_right_click,
		_step_book_close,
		# Milestone 2 controls.
		_step_pause_again,
		_step_group_all,
		_step_check_group_all,
		_step_group_missile,
		_step_check_group_missile,
		_step_group_inf,
		_step_check_group_inf,
		_step_add_on,
		_step_add_card,
		_step_check_add_card,
		_step_add_card,
		_step_check_remove_card,
		_step_add_off,
		_step_group_move,
		_step_check_group_move,
		_step_group_move_turn,
		_step_check_group_move_turn,
		_step_group_line,
		_step_check_group_line,
		_step_group_missile,
		_step_chip_long_press,
		_step_chip_long_press_check,
		_step_chip_long_press_outside,
		_step_chips_page_open,
		_step_chips_page,
		_step_chips_page_check,
		_step_chips_page_back,
		_step_upper_row_tap,
		_step_upper_row_press,
		_step_upper_row_check,
		_step_upper_row_done,
		_step_missile_buttons,
		_step_opt_row,
		_step_missile_skirm,
		_step_opt_row,
		_step_check_missile_pending,
		_step_shoot_enemy,
		_step_check_shoot_pending,
		_step_unpause,
		_step_check_missile_handover,
		_step_pause_again,
		_step_group_cav,
		_step_withdraw_button,
		_step_withdraw_confirm,
		_step_check_withdraw_pending,
		_step_withdraw_army_first,
		_step_check_withdraw_army_confirm,
		_step_withdraw_army_second,
		_step_check_withdraw_army_pending,
		_step_unpause,
		_step_check_withdraw_handover,
		_step_check_touch_targets,
		_step_menu_book_open,
		_step_check_menu_book,
		# Artillery.
		_step_art_start,
		_step_art_find,
		_step_group_missile_art,
		_step_check_group_missile_art,
		_step_art_card,
		_step_check_art_card,
		_step_art_deploy_tap,
		_step_opt_row,
		_step_check_art_deploy_pending,
		_step_art_shoot,
		_step_check_art_shoot_pending,
		_step_unpause,
		_step_check_art_handover,
		_step_check_art_packing,
		# Compact unit cards (26 player units).
		_step_cards_start,
		_step_cards_phone,
		_step_cards_check_phone,
		_step_cards_tap_last,
		_step_cards_check_tap,
		_step_cards_desktop,
		_step_cards_check_desktop,
		_step_cards_restore,
		# Battle controls (2026-10 additions).
		_step_bc_start,
		_step_bc_marker_click,
		_step_bc_check_marker,
		_step_bc_shift_click,
		_step_bc_check_shift,
		_step_bc_shift_card,
		_step_bc_check_shift_card,
		_step_bc_deselect,
		_step_bc_check_deselect,
		_step_bc_keys,
		_step_bc_check_keys,
		# Control groups (docs/design/ui.md "Control groups").
		_step_cg_assign,
		_step_cg_check_assign,
		_step_cg_select,
		_step_cg_check_select,
		_step_cg_again,
		_step_cg_check_centre,
		_step_cg_add,
		_step_cg_check_add,
		_step_cg_dead,
		_step_cg_settle,
		_step_cg_chip_tap,
		_step_cg_check_chip_tap,
		_step_cg_hold,
		_step_cg_check_hold,
		_step_cg_row,
		_step_cg_check_row,
		_step_cg_plus,
		_step_cg_check_plus,
		_step_cg_done,
		# Speed slider (solo).
		_step_sp_open,
		_step_sp_check_open,
		_step_sp_drag_down,
		_step_sp_drag_move,
		_step_sp_check_dragging,
		_step_sp_drag_up,
		_step_sp_check_applied,
		_step_sp_keys,
		_step_sp_check_keys,
		_step_sp_close,
		_step_sp_check_closed,
		_step_bc_controls_open,
		_step_bc_controls_check,
		_step_bc_controls_closed,
		_step_bc_three_pinch,
		_step_bc_three_pinch_move,
		_step_bc_three_pinch_up,
		_step_bc_check_three_pinch,
		_step_bc_three_down,
		_step_bc_three_move,
		_step_bc_check_three_ghost,
		_step_bc_three_up,
		_step_bc_check_three_orders,
		_step_bc_three_cancel_down,
		_step_bc_three_cancel_move,
		_step_bc_three_cancel_fourth,
		_step_bc_three_cancel_up,
		_step_bc_check_three_cancel,
		_step_bc_alt_down,
		_step_bc_alt_drag,
		_step_bc_alt_wheel,
		_step_bc_check_alt_ghost,
		_step_bc_alt_up,
		_step_bc_check_alt_orders,
		_step_bc_box_down,
		_step_bc_box_drag,
		_step_bc_check_box_drawn,
		_step_bc_box_up,
		_step_bc_check_box,
		# Total War: Rome mouse scheme (real mouse; touch steps above/below unchanged).
		_step_rm_ground_deselect,
		_step_rm_check_deselect,
		_step_rm_select_replace,
		_step_rm_check_replace,
		_step_rm_box_down,
		_step_rm_box_drag,
		_step_rm_box_up,
		_step_rm_check_box,
		_step_rm_right_move,
		_step_rm_check_move,
		_step_rm_right_attack,
		_step_rm_check_attack,
		_step_rm_right_drag,
		_step_rm_check_drag,
		# Card strip: drag to reorder (a view-only mapping).
		_step_ro_start,
		_step_ro_mouse_up,
		_step_ro_check_mouse,
		_step_ro_click,
		_step_ro_check_click,
		_step_ro_group,
		_step_ro_touch_down,
		_step_ro_touch_wait,
		_step_ro_touch_drag,
		_step_ro_touch_up,
		_step_ro_check_touch,
		_step_ro_short_drag,
		_step_ro_check_short,
		_step_ro_pages,
		_step_ro_check_pages,
		# Gate doorway taps (defender of a walled city).
		_step_gd_start,
		_step_gd_tap_door,
		_step_gd_check_door,
		_step_gd_tap_door_marker,
		_step_gd_check_door_marker,
		_step_gd_tap_marker,
		_step_gd_check_marker,
		_step_hover_touch,
		_step_hover_mouse,
		_step_hover_mouse2,
		# Click / tap a wall stretch to man it (no Man the wall button).
		_step_wc_click,
		_step_wc_check_click,
		_step_wc_tap,
		_step_wc_check_tap,
		_step_wc_door,
		_step_wc_check_door,
		_step_wc_down,
		_step_wc_check_down,
		_step_eq_start,
		_step_eq_tap_piece,
		_step_eq_check_piece,
		_step_eq_tap_wall,
		_step_eq_check_wall,
		_step_eq_drop,
		_step_eq_check_drop,
		_step_eq_plant,
		_step_eq_tap_planted,
		_step_eq_check_planted,
		_step_aw_tap_tower,
		_step_aw_check_tower,
		_step_aw_tap_wall,
		_step_aw_check_wall,
		_step_en_drop,
		_step_en_check_drop,
		_step_en_tap,
		_step_en_check_tap,
		# Ammunition kinds and resupply: the Ammo toggle, Forage in woods,
		# Refill at a wagon, Drop for the wagon's crew.
		_step_rs_start,
		_step_rs_ammo,
		_step_rs_ammo_tap,
		_step_opt_row,
		_step_rs_check_ammo,
		_step_rs_forage,
		_step_opt_row,
		_step_rs_check_forage,
		_step_rs_wait,
		_step_rs_refill,
		_step_opt_row,
		_step_rs_check_refill,
		# Elephants: "Kill elephant" shows while ours run amok; a tap
		# orders their drivers to kill them.
		_step_el_start,
		_step_el_run,
		_step_el_check_button,
		_step_el_tap,
		_step_el_check_kill,
		# War dogs: Release for selected handlers, then a tap on an enemy.
		_step_dog_start,
		_step_dog_select,
		_step_dog_check_button,
		_step_dog_arm,
		_step_opt_row,
		_step_dog_check_armed,
		_step_dog_tap_enemy,
		_step_dog_check_order,
		_step_dog_check_out,
		# A fleet at the shore (2026-11-05): a tap on a ship's card selects her, a tap on Land sends her party ashore.
		_step_ship_start,
		_step_ship_select,
		_step_ship_check_chip,
		_step_ship_land,
		_step_ship_check_order,
		# Field works in the deployment: the palette, a stakes line dragged,
		# turned by a second tap, taken back, a caltrop field, ready.
		_step_fw_start,
		_step_fw_check_palette,
		_step_fw_arm_stakes,
		_step_fw_drag_begin,
		_step_fw_drag_move,
		_step_fw_drag_end,
		_step_fw_settle,
		_step_fw_check_line,
		_step_fw_tap_turn,
		_step_fw_settle,
		_step_fw_check_turn,
		_step_fw_arm_remove,
		_step_fw_tap_remove,
		_step_fw_settle,
		_step_fw_check_remove,
		_step_fw_arm_caltrops,
		_step_fw_tap_caltrops,
		_step_fw_settle,
		_step_fw_check_caltrops,
		_step_fw_ready,
		_step_fw_settle,
		_step_fw_check_ready,
		# Ordering into crowds: a tap on our own unit with a selection moves.
		_step_cr_start,
		_step_cr_select,
		_step_cr_tap_friend,
		_step_cr_check_friend,
		_step_cr_long,
		_step_cr_check_long,
		_step_cr_dbl,
		_step_cr_check_dbl,
		_step_cr_foot,
		_step_cr_check_foot,
		_step_cr_tap_enemy,
		_step_cr_check_enemy,
		_step_cr_tap_ground,
		_step_cr_check_ground,
		# Undo the last order batch (button, Ctrl+Z, empty stack).
		_step_ud_start,
		_step_ud_move,
		_step_ud_group,
		_step_ud_check_group,
		_step_ud_key,
		_step_ud_check_key,
		_step_ud_button,
		_step_ud_check_button,
		_step_ud_empty,
		_step_ud_check_empty,
		# Waypoints: the touch toggle appends, a dot tap removes, the
		# selection and a two-finger tap turn it off; Shift + right click
		# appends, Shift + left click on a dot removes; Undo restores the
		# queue (also one the sim has popped from); the chain preview.
		_step_wp_start,
		_step_wp_toggle,
		_step_wp_tap1,
		_step_wp_tap2,
		_step_wp_tap3,
		_step_wp_check_touch,
		_step_wp_tap_dot,
		_step_wp_check_dot,
		_step_wp_sel_change,
		_step_wp_check_sel_off,
		_step_wp_two_finger,
		_step_wp_check_two_finger,
		_step_wp_shift_right,
		_step_wp_check_shift_right,
		_step_wp_shift_rdrag,
		_step_wp_check_shift_rdrag,
		_step_wp_shift_left_dot,
		_step_wp_check_shift_left,
		_step_wp_undo,
		_step_wp_check_undo,
		_step_wp_pop_halt,
		_step_wp_check_pop_undo,
		# Confirm orders: the placement tool (ghost by tap and drag, handles, Go, X, Waypoint, the guards, the Undo toast).
		_step_pl_start,
		_step_pl_select,
		_step_pl_tap,
		_step_pl_check_tap,
		_step_pl_body_down,
		_step_pl_body_up,
		_step_pl_check_body,
		_step_pl_front_down,
		_step_pl_front_up,
		_step_pl_check_front,
		_step_pl_end_down,
		_step_pl_end_up,
		_step_pl_check_end,
		_step_pl_retap,
		_step_pl_check_retap,
		_step_pl_run,
		_step_pl_go,
		_step_pl_check_go,
		_step_pl_undo,
		_step_pl_check_undo,
		_step_pl_x_setup,
		_step_pl_x,
		_step_pl_check_x,
		_step_pl_drag_down,
		_step_pl_drag_up,
		_step_pl_check_drag,
		_step_pl_enemy,
		_step_pl_check_enemy,
		_step_pl_double_a,
		_step_pl_double_b,
		_step_pl_check_double,
		_step_pl_pinch,
		_step_pl_check_pinch,
		_step_pl_after_wait,
		_step_pl_check_after,
		_step_pl_wp_a,
		_step_pl_wp_b,
		_step_pl_check_wp,
		_step_pl_group,
		_step_pl_check_group,
		_step_pl_two_finger,
		_step_pl_check_two_finger,
		_step_pl_off_quick,
		_step_pl_check_off_quick,
		_step_pl_off_hold_down,
		_step_pl_off_hold_wait,
		_step_pl_off_hold_up,
		_step_pl_check_off_hold,
		# The placement tool in the deployment phase (the zone's rule kept).
		_step_pd_start,
		_step_pd_tap_in,
		_step_pd_check_in,
		_step_pd_go,
		_step_pd_settle,
		_step_pd_check_go,
		_step_pd_tap_out,
		_step_pd_check_out,
		_step_pd_go_out,
		_step_pd_settle,
		_step_pd_check_go_out,
		# Attack as the last waypoint (needs the sim's WP_ATTACK).
		_step_wa_start,
		_step_wa_tap_ground,
		_step_wa_tap_enemy,
		_step_wa_check,
		_step_wa_remove,
		_step_wa_check_removed,
		_step_wk_key,
		_step_wk_tap_enemy,
		_step_wk_overlay,
		_step_wk_shot,
		# The caracole's phase on the card, and the double tap's charge flag.
		_step_car_start,
		_step_car_check,
		_step_car_double_a,
		_step_car_double_b,
		_step_car_check_double,
		# Campaign battle Leave: ignored in the first seconds, then a modal
		# (Stay keeps the battle, Leave exits).
		_step_lv_start,
		_step_lv_early,
		_step_lv_check_early,
		_step_lv_check_ask,
		_step_lv_check_stay,
		_step_lv_check_ask2,
		_step_lv_check_left,
		# Heroes and agents: the act buttons in the order row, the keys, a
		# refusal toast, Sabotage then a tap on the enemy battery.
		_step_ch_start,
		_step_ch_select,
		_step_ch_check_buttons,
		_step_ch_check_refused,
		_step_ch_check_key,
		_step_ch_check_armed,
		_step_ch_check_order,
		_step_done,
	]


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 5:
		return false
	if _battle_loading():
		return false   # (a battle started from the menu sets itself up a step a frame under its loading plate)
	if wait > 0:
		wait -= 1
		return false
	if steps.is_empty():
		return false
	var s: Callable = steps.pop_front()
	s.call()
	wait = 2
	return false


## A Battle node of the tree is still setting itself up (or its plate is still lifting): the steps wait.
func _battle_loading() -> bool:
	for n in root.get_children():
		if n.get("loaded") == false or n.get("loading") != null:
			return true
	return false


# ------------------------------------------------------------- helpers ---

## World position -> window position (what parse_input_event expects; the
## viewport then applies the inverse stretch transform).
func _world_to_screen(w: Vector2) -> Vector2:
	return _vp_to_window(battle.world_to_screen(w))


func _vp_to_window(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


func _unit_screen(u: int) -> Vector2:
	var sim := battle.sim
	return _world_to_screen(Vector2(sim.u_cx[u], sim.u_cy[u]) / 1024.0 * Battle.PX_PER_M)


## Centre the camera on a world point given in sim units.
func _focus(x: int, y: int) -> void:
	battle._cam_to(Vector2(x, y) / 1024.0 * Battle.PX_PER_M)
	battle.camera.force_update_scroll()


func _touch(idx: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = pos
	e.pressed = pressed
	Input.parse_input_event(e)


func _drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = pos
	e.relative = rel
	Input.parse_input_event(e)


func _tap_control(c: Control) -> void:
	_no_double_tap()
	_open_more_for(c)
	var p := _vp_to_window(c.get_global_rect().get_center())
	_touch(0, p, true)
	_touch(0, p, false)


## Hold a control down for 0.7 s (the steps that follow wait and lift), e.g. a chip's long press.
func _long_press_control(c: Control) -> void:
	_no_double_tap()
	_open_more_for(c)
	_lpc_pos = _vp_to_window(c.get_global_rect().get_center())
	_lpc_t0 = Time.get_ticks_msec()
	_touch(0, _lpc_pos, true)
	steps.push_front(_step_lpc_up)
	steps.push_front(_step_lpc_wait)


func _step_lpc_wait() -> void:
	if Time.get_ticks_msec() - _lpc_t0 < 700:
		steps.push_front(_step_lpc_wait)


func _step_lpc_up() -> void:
	_touch(0, _lpc_pos, false)


## A chip that did not fit the bar (a phone-width viewport with a wide selection capsule) lives in the More popover:
## open it, and lay it out at once, so the tap lands on the chip.
func _open_more_for(c: Control) -> void:
	if not is_instance_valid(battle) or battle.hud == null:
		return
	var h = battle.hud
	if h.more_box == null or c.get_parent() != h.more_box:
		return
	if not h.more_panel.visible:
		h._set_more_open(true)
	h.more_panel.notification(Container.NOTIFICATION_SORT_CHILDREN)
	h.more_box.notification(Container.NOTIFICATION_SORT_CHILDREN)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		failures += 1


func _no_double_tap() -> void:
	if is_instance_valid(battle):
		battle._last_tap_time = -10.0


func _sel_set() -> Array:
	var a: Array = []
	for u in battle.selection:
		a.append(u)
	a.sort()
	return a


# --------------------------------------------------------------- steps ---

func _step_find_units() -> void:
	var sim := battle.sim
	for u in sim.n_units:
		var ty: int = sim.u_type[u]
		if sim.u_side[u] == 0:
			if ty == UT.HEAVY and u_inf < 0:
				u_inf = u
			elif ty == UT.PIKE and u_pike < 0:
				u_pike = u
			elif ty == UT.ARCHER and u_arch < 0:
				u_arch = u
			elif ty == UT.CAVALRY and u_cav < 0:
				u_cav = u
		elif u_enemy < 0:
			u_enemy = u
	_check(u_inf >= 0 and u_pike >= 0 and u_arch >= 0 and u_cav >= 0 and u_enemy >= 0,
		"skirmish has heavy, pike, archer and cavalry units (%d %d %d %d)" % [u_inf, u_pike, u_arch, u_cav])
	var vis := 0
	var vr := battle.get_viewport_rect()
	for u in sim.n_units:
		# is_over_ui takes viewport coordinates (not window coordinates).
		var p := battle.world_to_screen(Vector2(sim.u_cx[u], sim.u_cy[u]) / 1024.0 * Battle.PX_PER_M)
		if vr.has_point(p) and not battle.hud.is_over_ui(p):
			vis += 1
		else:
			print("  unit %d off screen or under the HUD at %s" % [u, str(p)])
	_check(vis == sim.n_units, "initial camera frames every unit clear of the HUD (%d/%d)" % [vis, sim.n_units])


func _step_pause() -> void:
	battle._toggle_pause()  # keep the sim still so screen positions hold


func _step_tap_select() -> void:
	_no_double_tap()
	var p := _unit_screen(u_inf)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_check_selected() -> void:
	_check(battle.selected == u_inf and battle.selection.size() == 1,
		"tap on own unit selects it (selected=%d)" % battle.selected)


var _line_a := Vector2.ZERO
var _line_b := Vector2.ZERO


func _step_drag_line_begin() -> void:
	# Draw a line left to right, 40 m long, 30 m in front of the unit.
	var sim := battle.sim
	_focus(sim.u_ax[u_inf], sim.u_ay[u_inf] - 30 * 1024)
	var w := Vector2(sim.u_ax[u_inf], sim.u_ay[u_inf] - 30 * 1024) / 1024.0 * Battle.PX_PER_M
	_line_a = _world_to_screen(w - Vector2(20, 0) * Battle.PX_PER_M)
	_line_b = _world_to_screen(w + Vector2(20, 0) * Battle.PX_PER_M)
	_touch(0, _line_a, true)


func _step_drag_line_move() -> void:
	var mid := _line_a.lerp(_line_b, 0.5)
	_drag(0, mid, mid - _line_a)
	_drag(0, _line_b, _line_b - mid)


func _step_drag_line_end() -> void:
	_check(battle.overlay.preview_on and battle.overlay.preview_ok, "drag shows formation preview")
	_touch(0, _line_b, false)
	battle.sim.step()  # apply queued order


func _step_check_line_order() -> void:
	var sim := battle.sim
	var files: int = sim.u_files[u_inf]
	_check(sim.u_order[u_inf] == BattleSim.O_MOVE, "drag line issues a move (order=%d)" % sim.u_order[u_inf])
	_check(absi(files - 36) <= 1, "line length sets frontage (files=%d, expect ~36 for 40 m)" % files)
	_check(absi(((sim.u_dface[u_inf] - 768 + 512) & 1023) - 512) <= 2, "left-to-right drag faces up (facing=%d)" % sim.u_dface[u_inf])


func _step_tap_enemy() -> void:
	_no_double_tap()
	var sim := battle.sim
	_focus(sim.u_cx[u_enemy], sim.u_cy[u_enemy])
	var p := _unit_screen(u_enemy)
	_touch(0, p, true)
	_touch(0, p, false)
	battle.sim.step()


func _step_check_attack() -> void:
	var sim := battle.sim
	_check(sim.u_order[u_inf] == BattleSim.O_ATTACK and sim.u_side[sim.u_target[u_inf]] == 1,
		"tap on enemy issues attack (order=%d target=%d)" % [sim.u_order[u_inf], sim.u_target[u_inf]])
	_check(sim.u_run[u_inf] == 0, "single tap attack walks")


var _ground := Vector2.ZERO


func _step_double_tap_ground_1() -> void:
	_no_double_tap()
	var sim := battle.sim
	var g := Vector2(sim.u_ax[u_inf] - 40 * 1024, sim.u_ay[u_inf] + 10 * 1024)
	_focus(int(g.x), int(g.y))
	_ground = _world_to_screen(g / 1024.0 * Battle.PX_PER_M)
	_touch(0, _ground, true)
	_touch(0, _ground, false)


func _step_double_tap_ground_2() -> void:
	_touch(0, _ground, true)
	_touch(0, _ground, false)
	battle.sim.step()


func _step_check_run_move() -> void:
	var sim := battle.sim
	_check(sim.u_order[u_inf] == BattleSim.O_MOVE and sim.u_run[u_inf] == 1,
		"double tap on ground moves at the run (order=%d run=%d)" % [sim.u_order[u_inf], sim.u_run[u_inf]])


var _zoom_before := 0.0
var _order_count_before := 0


func _step_pinch_begin() -> void:
	_no_double_tap()
	_zoom_before = battle.camera.zoom.x
	_order_count_before = battle.sim._order_seq
	var c := _vp_to_window(Vector2(500, 260))
	_touch(0, c - Vector2(50, 0), true)
	_touch(1, c + Vector2(50, 0), true)


func _step_pinch_move() -> void:
	var c := _vp_to_window(Vector2(500, 260))
	_drag(0, c - Vector2(100, 0), Vector2(-50, 0))
	_drag(1, c + Vector2(100, 0), Vector2(50, 0))


func _step_pinch_end() -> void:
	var c := _vp_to_window(Vector2(500, 260))
	_touch(0, c - Vector2(100, 0), false)
	_touch(1, c + Vector2(100, 0), false)


func _step_check_pinch() -> void:
	var z := battle.camera.zoom.x
	_check(z > _zoom_before * 1.5, "pinch out zooms in (%.3f -> %.3f)" % [_zoom_before, z])
	_check(battle.sim._order_seq == _order_count_before, "pinch issues no orders")


func _step_select_for_two() -> void:
	battle._select(u_inf)


var _pan_cam0 := Vector2.ZERO


func _step_two_pan_begin() -> void:
	_no_double_tap()
	battle.camera.force_update_scroll()
	_pan_cam0 = battle.camera.position
	var c := _vp_to_window(Vector2(500, 260))
	_touch(0, c - Vector2(50, 0), true)
	_touch(1, c + Vector2(50, 0), true)


func _step_two_pan_move() -> void:
	var c := _vp_to_window(Vector2(500, 260))
	_drag(0, c - Vector2(50, -40), Vector2(0, 40))
	_drag(1, c + Vector2(50, 40), Vector2(0, 40))


func _step_two_pan_end() -> void:
	var c := _vp_to_window(Vector2(500, 260))
	_touch(0, c - Vector2(50, -40), false)
	_touch(1, c + Vector2(50, 40), false)


func _step_check_two_pan_keeps() -> void:
	_check(battle.selection.size() == 1, "two-finger pan does not deselect")
	# Both fingers moved 40 px down (viewport): the board follows the midpoint 1:1
	# (2026-11-01: _zoom_at read a stale canvas transform and undid most of the pan).
	var d := battle.camera.position - _pan_cam0
	var want := -40.0 / root.get_final_transform().get_scale().y / battle.camera.zoom.x   # (40 window px)
	_check(absf(d.y - want) < 1.0 / battle.camera.zoom.x and absf(d.x) < 1.0 / battle.camera.zoom.x,
		"two-finger pan with a unit selected moves the camera with the midpoint (%.1f, want %.1f)" % [d.y, want])


## Second finger over the HUD while the first is on the field (a thumb on the chip rows): it joins the pan.
## The events go straight to the battle's handler, as they would after passing the HUD's pass-through panels.
var _hud_p0 := Vector2.ZERO
var _hud_p1 := Vector2.ZERO
var _hud_orders := 0


func _bt(idx: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = pos
	e.pressed = pressed
	battle._unhandled_input(e)


func _bd(idx: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = pos
	battle._unhandled_input(e)


func _step_hud_pan_begin() -> void:
	_no_double_tap()
	battle.camera.force_update_scroll()
	_pan_cam0 = battle.camera.position
	_hud_orders = battle.sim._order_seq
	_hud_p0 = Vector2(500, 260)
	_hud_p1 = Vector2(-1, -1)
	var vr := battle.get_viewport_rect()
	for c in battle.hud._ui_controls:
		if c.visible and c.is_visible_in_tree():
			var r: Rect2 = c.get_global_rect().intersection(vr)
			if r.size.x > 4 and r.size.y > 4 and r.get_center().y > vr.size.y * 0.5:
				_hud_p1 = r.get_center()
				break
	_check(_hud_p1.x >= 0.0 and battle.hud.is_over_ui(_hud_p1), "a HUD point for the thumb (%s)" % str(_hud_p1))
	_bt(0, _hud_p0, true)
	_bt(1, _hud_p1, true)


func _step_hud_pan_move() -> void:
	for k in range(1, 4):
		_bd(0, _hud_p0 + Vector2(10 * k, 0))
		_bd(1, _hud_p1 + Vector2(10 * k, 0))


func _step_hud_pan_end() -> void:
	_check(battle._gesture_multi and not battle.overlay.preview_on, "a second finger over the HUD joins the gesture (no order line)")
	_bt(0, _hud_p0 + Vector2(30, 0), false)
	_bt(1, _hud_p1 + Vector2(30, 0), false)


func _step_check_hud_pan() -> void:
	var d := battle.camera.position - _pan_cam0
	var want := -30.0 / battle.camera.zoom.x
	_check(absf(d.x - want) < 1.0 / battle.camera.zoom.x and absf(d.y) < 1.0 / battle.camera.zoom.x,
		"two-finger pan with the second finger over the HUD moves the camera (%.1f, want %.1f)" % [d.x, want])
	_check(battle.sim._order_seq == _hud_orders and battle.selection.size() == 1, "the HUD-thumb pan issues no order and keeps the selection")
	# A lone finger over the HUD still starts nothing on the field.
	_bt(0, _hud_p1, true)
	_check(battle._touches.is_empty(), "a single finger over the HUD does not join the field")
	_bt(0, _hud_p1, false)


## After the pan (and the 300 ms stray-tap guard) the next single finger is a normal tap.
func _step_after_pan_tap() -> void:
	_no_double_tap()
	battle._multi_end_ms = -100000
	battle._select(-1)
	_focus(battle.sim.u_cx[u_inf], battle.sim.u_cy[u_inf])
	var p := _unit_screen(u_inf)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_check_after_pan_tap() -> void:
	_check(not battle._gesture_multi and battle._touches.is_empty(), "the next single finger after a pan is not a multi gesture")
	_check(battle.selected == u_inf, "a tap after a two-finger pan selects (selected=%d, want %d)" % [battle.selected, u_inf])


func _step_two_tap() -> void:
	_no_double_tap()
	var c := _vp_to_window(Vector2(500, 260))
	_touch(0, c - Vector2(50, 0), true)
	_touch(1, c + Vector2(50, 0), true)
	_touch(0, c - Vector2(50, 0), false)
	_touch(1, c + Vector2(50, 0), false)


func _step_check_two_tap() -> void:
	_check(battle.selection.is_empty() and battle.selected == -1, "two-finger tap deselects all")


func _step_tap_card() -> void:
	_no_double_tap()
	battle._select(-1)
	_tap_control(battle.hud._cards[u_pike])


func _step_check_card() -> void:
	_check(battle.selected == u_pike, "tapping a unit card selects that unit (selected=%d)" % battle.selected)
	_check(battle.sim.u_order[u_pike] == BattleSim.O_NONE, "card tap does not leak a ground order")


var _orders_seq_before := 0


func _step_tap_orders_toggle() -> void:
	_orders_seq_before = battle.sim._order_seq
	_tap_control(battle.hud.orders_button)


func _step_check_orders_on() -> void:
	_check(Battle.show_all_orders and battle.overlay.show_all_orders, "orders toggle turns the all-orders overlay on")
	_check(battle.sim._order_seq == _orders_seq_before, "orders toggle tap does not leak a ground order")
	_check(int(battle._input_counts.get("orders_overlay_on", 0)) == 1, "orders toggle counted in telemetry input counters")


func _step_check_orders_off() -> void:
	_check(not Battle.show_all_orders and not battle.overlay.show_all_orders, "second tap turns the overlay off")
	_check(battle.sim._order_seq == _orders_seq_before, "second toggle tap does not leak an order")


# ---- orders given while paused must show immediately (no sim tick) ----

var _paused_tick := 0
var _predicted := {}


func _draw_line_order(u: int, ahead_m: int, half_m: int) -> Vector2:
	var sim := battle.sim
	var w := Vector2(sim.u_ax[u], sim.u_ay[u] - ahead_m * 1024) / 1024.0 * Battle.PX_PER_M
	var a := _world_to_screen(w - Vector2(half_m, 0) * Battle.PX_PER_M)
	var b := _world_to_screen(w + Vector2(half_m, 0) * Battle.PX_PER_M)
	_touch(0, a, true)
	_drag(0, a.lerp(b, 0.5), (b - a) * 0.5)
	_drag(0, b, (b - a) * 0.5)
	_touch(0, b, false)
	return w * (1024.0 / Battle.PX_PER_M)  # expected front centre in sim units


var _expect_c := Vector2.ZERO


func _step_center_camera() -> void:
	# Keep the gesture away from HUD panels: centre the view ahead of the unit.
	var sim := battle.sim
	_focus(sim.u_ax[u_inf], sim.u_ay[u_inf] - 60 * 1024)


func _step_paused_move_1() -> void:
	_no_double_tap()
	if not battle.paused:
		battle._toggle_pause()
	battle._select(u_inf)
	_paused_tick = battle.sim.tick
	_expect_c = _draw_line_order(u_inf, 50, 15)


func _pending_ok(u: int, expect_files: int, what: String) -> void:
	var o: Variant = battle.orders
	var ov := battle.overlay
	_check(battle.sim.tick == _paused_tick, "%s: no sim tick elapsed (tick %d)" % [what, battle.sim.tick])
	_check(o.has_pending(u), "%s: order recorded as pending in the view" % what)
	_check(battle.sim.u_order[u] != BattleSim.O_MOVE or battle.sim.u_dy[u] != ov._v(u, "dy"), "%s: sim has not applied it yet" % what)
	_check(ov._v(u, "order") == BattleSim.O_MOVE, "%s: overlay draws a move for the unit" % what)
	var dx: int = ov._v(u, "dx")
	var dy: int = ov._v(u, "dy")
	_check(absf(dx - _expect_c.x) < 1500 and absf(dy - _expect_c.y) < 1500,
		"%s: drawn destination matches the gesture (%d,%d vs %.0f,%.0f)" % [what, dx, dy, _expect_c.x, _expect_c.y])
	_check(absi(ov._v(u, "files") - expect_files) <= 1, "%s: drawn frontage %d files (expect ~%d)" % [what, ov._v(u, "files"), expect_files])


func _step_paused_check_1() -> void:
	_pending_ok(u_inf, 27, "paused move")  # 30 m line -> ~27 files


func _step_paused_move_2() -> void:
	_expect_c = _draw_line_order(u_inf, 70, 10)


func _step_paused_check_2() -> void:
	_pending_ok(u_inf, 18, "replacement paused move")  # 20 m line -> ~18 files
	_predicted = {}
	for k in ["order", "dx", "dy", "dface", "files", "run", "target"]:
		_predicted[k] = battle.overlay._v(u_inf, k)


func _step_unpause() -> void:
	_paused_tick = battle.sim.tick
	if battle.paused:
		battle._toggle_pause()


func _handover(u: int, keys: Array, what: String) -> bool:
	if battle.sim.tick <= _paused_tick:
		return false  # wait for the first tick
	var sim := battle.sim
	_check(not battle.orders.has_pending(u), "%s: after unpause the pending entry is dropped" % what)
	var same := true
	for k in keys:
		var simv: int = (sim.get("u_" + k) as PackedInt32Array)[u]
		if simv != _predicted[u][k]:
			same = false
			printerr("  mismatch %s: predicted %d sim %d" % [k, _predicted[u][k], simv])
	_check(same, "%s: sim state after applying equals what was drawn while paused (no jump)" % what)
	return true


func _step_check_handover() -> void:
	var pred := _predicted
	_predicted = {u_inf: pred}
	if not _handover(u_inf, pred.keys(), "move"):
		_predicted = pred
		steps.push_front(_step_check_handover)
		return
	_check(battle.overlay._v(u_inf, "dx") == pred["dx"], "overlay now reads the same destination from the sim")


# ---- milestone 2: groups, multi-select, missiles, withdrawal ----

func _step_pause_again() -> void:
	if not battle.paused:
		battle._toggle_pause()
	_paused_tick = battle.sim.tick


func _step_group_all() -> void:
	_tap_control(battle.hud.group_buttons["all"])


## Ready player units whose filter group (UT.filter_group) is `group`.
func _ready_group_units(group: String) -> Array:
	var a: Array = []
	var sim := battle.sim
	for u in sim.n_units:
		if sim.u_side[u] == 0 and sim.u_state[u] == BattleSim.U_READY and UT.filter_group(sim.u_type[u]) == group:
			a.append(u)
	return a


func _ready_player_units(classes: Array) -> Array:
	var a: Array = []
	var sim := battle.sim
	for u in sim.n_units:
		if sim.u_side[u] == 0 and sim.u_state[u] == BattleSim.U_READY and UT.cls(sim.u_type[u]) in classes:
			a.append(u)
	return a


func _step_check_group_all() -> void:
	var want := _ready_player_units([UT.CLS_INF, UT.CLS_PIKE, UT.CLS_MISSILE, UT.CLS_CAV])
	_check(_sel_set() == want, "All selects every ready unit (%s vs %s)" % [str(_sel_set()), str(want)])


func _step_group_missile() -> void:
	_tap_control(battle.hud.group_buttons["skirmish"])


func _step_check_group_missile() -> void:
	_check(_sel_set() == [u_arch], "Missile selects the archers (%s)" % str(_sel_set()))
	_check(battle.hud.fire_button.visible and battle.hud.skirm_button.visible,
		"fire and skirmish buttons shown for missile troops")


func _step_group_inf() -> void:
	_tap_control(battle.hud.group_buttons["line"])


func _step_check_group_inf() -> void:
	var want := _ready_group_units("line")
	_check(_sel_set() == want, "Line selects the line troops (%s vs %s)" % [str(_sel_set()), str(want)])
	_check(not battle.hud.fire_button.visible, "fire button hidden without missile troops")


func _step_add_on() -> void:
	_tap_control(battle.hud.add_button)


func _step_add_card() -> void:
	_tap_control(battle.hud._cards[u_arch])


func _step_check_add_card() -> void:
	_check(battle.add_mode, "+ Add toggles add mode on")
	var want := _ready_group_units("line")
	want.append(u_arch)
	want.sort()
	_check(_sel_set() == want, "card tap in add mode adds the unit (%s)" % str(_sel_set()))


func _step_check_remove_card() -> void:
	var want := _ready_group_units("line")
	_check(_sel_set() == want, "second card tap in add mode removes it (%s)" % str(_sel_set()))


func _step_add_off() -> void:
	_tap_control(battle.hud.add_button)


var _rel_before := Vector2.ZERO
var _cent_target := Vector2.ZERO


func _pair_rel(a: int, b: int, kx: String, ky: String) -> Vector2:
	var ov := battle.overlay
	return Vector2(ov._v(b, kx) - ov._v(a, kx), ov._v(b, ky) - ov._v(a, ky))


func _step_group_move() -> void:
	_no_double_tap()
	_check(not battle.add_mode, "+ Add toggles add mode off")
	var sim := battle.sim
	_rel_before = _pair_rel(u_inf, u_pike, "ax", "ay")
	var cx := (battle.overlay._v(u_inf, "ax") + battle.overlay._v(u_pike, "ax")) / 2
	var cy := (battle.overlay._v(u_inf, "ay") + battle.overlay._v(u_pike, "ay")) / 2
	# Straight ahead of the primary unit: no rotation of the group.
	var face: int = battle.overlay._v(battle.selected, "face")
	var f := Vector2(cos(face * TAU / 1024.0), sin(face * TAU / 1024.0))
	_cent_target = Vector2(cx, cy) + f * 40.0 * 1024.0
	_focus(int(_cent_target.x), int(_cent_target.y))
	var p := _world_to_screen(_cent_target / 1024.0 * Battle.PX_PER_M)
	_touch(0, p, true)
	_touch(0, p, false)
	_check(sim.tick == _paused_tick, "group move given while paused")


func _step_check_group_move() -> void:
	var ov := battle.overlay
	_check(ov._v(u_inf, "order") == BattleSim.O_MOVE and ov._v(u_pike, "order") == BattleSim.O_MOVE,
		"tap on ground moves every selected unit")
	var rel := _pair_rel(u_inf, u_pike, "dx", "dy")
	_check(rel.distance_to(_rel_before) < 2.0 * 1024.0,
		"group move keeps the units' relative positions (%s vs %s)" % [str(rel / 1024.0), str(_rel_before / 1024.0)])
	var c := Vector2(ov._v(u_inf, "dx") + ov._v(u_pike, "dx"), ov._v(u_inf, "dy") + ov._v(u_pike, "dy")) * 0.5
	_check(c.distance_to(_cent_target) < 2.0 * 1024.0, "group centre goes where tapped")


func _step_group_move_turn() -> void:
	_no_double_tap()
	# Tap well to the right of the group: it wheels to face that way.
	var ov := battle.overlay
	var cx := (ov._v(u_inf, "ax") + ov._v(u_pike, "ax")) / 2
	var cy := (ov._v(u_inf, "ay") + ov._v(u_pike, "ay")) / 2
	_cent_target = Vector2(cx + 60 * 1024, cy)
	_focus(int(_cent_target.x), int(_cent_target.y))
	var p := _world_to_screen(_cent_target / 1024.0 * Battle.PX_PER_M)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_check_group_move_turn() -> void:
	var ov := battle.overlay
	var rel := _pair_rel(u_inf, u_pike, "dx", "dy")
	_check(absf(rel.length() - _rel_before.length()) < 2.0 * 1024.0,
		"turning group move keeps the spacing (%.1f m vs %.1f m)" % [rel.length() / 1024.0, _rel_before.length() / 1024.0])
	var df: int = ov._v(u_inf, "dface")
	_check(absi(((df - 0 + 512) & 1023) - 512) < 40, "group faces its direction of travel (dface %d)" % df)


func _step_group_line() -> void:
	_no_double_tap()
	var sim := battle.sim
	# A 70 m line left to right, 50 m ahead of the group.
	var cx := (sim.u_ax[u_inf] + sim.u_ax[u_pike]) / 2
	var cy := mini(sim.u_ay[u_inf], sim.u_ay[u_pike]) - 50 * 1024
	_focus(cx, cy)
	var w := Vector2(cx, cy) / 1024.0 * Battle.PX_PER_M
	var a := _world_to_screen(w - Vector2(35, 0) * Battle.PX_PER_M)
	var b := _world_to_screen(w + Vector2(35, 0) * Battle.PX_PER_M)
	_touch(0, a, true)
	_drag(0, a.lerp(b, 0.5), (b - a) * 0.5)
	_drag(0, b, (b - a) * 0.5)
	_touch(0, b, false)


func _step_check_group_line() -> void:
	var ov := battle.overlay
	var sim := battle.sim
	var units := [u_inf, u_pike]
	units.sort_custom(func(a: int, b: int) -> bool: return ov._v(a, "dx") < ov._v(b, "dx"))
	var l: int = units[0]
	var r: int = units[1]
	var lw := (ov._v(l, "files") - 1) * UT.stat(sim.u_type[l], "file_sp") / 2
	var rw := (ov._v(r, "files") - 1) * UT.stat(sim.u_type[r], "file_sp") / 2
	var gap := (ov._v(r, "dx") - rw) - (ov._v(l, "dx") + lw)
	_check(absi(ov._v(l, "dy") - ov._v(r, "dy")) < 1024, "drag lines the group up on one front line")
	_check(gap > 0 and gap < 5 * 1024, "units side by side without overlap (gap %.1f m)" % (gap / 1024.0))
	var total := (ov._v(r, "dx") + rw) - (ov._v(l, "dx") - lw)
	_check(absi(total - 70 * 1024) < 6 * 1024, "the group fills the drawn line (%.1f m of 70)" % (total / 1024.0))
	for u in units:
		_check(absi(((ov._v(u, "dface") - 768 + 512) & 1023) - 512) <= 2, "lined-up unit %d faces up" % u)


## A long press on a chip (docs/design/ui.md "Chip clusters and the long-press explanation"): the explanation opens,
## the chip's own tap does not fire, a press outside closes it; the short tap that follows (_step_missile_buttons) still
## opens the options popover.
func _step_chip_long_press() -> void:
	_chip_fire_before = battle.sim.u_fire[u_arch]
	_chip_orders_before = battle.sim._order_seq
	_long_press_control(battle.hud.fire_button)


func _step_chip_long_press_check() -> void:
	var h = battle.hud
	_check(h.explain_panel.visible and h.explain_box.get_node("ex_title").text == "Fire",
		"a long press on the Fire chip opens its explanation (title Fire)")
	_check(h.explain_box.has_node("ex_row_1") and h.explain_box.has_node("ex_row_0") and h.explain_box.has_node("ex_book"),
		"the explanation lists the states and the Unit book link")
	_check(not h.opt_panel.visible and battle.sim._order_seq == _chip_orders_before and battle.sim.u_fire[u_arch] == _chip_fire_before,
		"the long press gave no tap: no options popover, no order")
	_check(h.explain_panel.get_global_rect().end.y <= h.fire_button.get_global_rect().position.y + 0.5,
		"the explanation sits above the chip")


func _step_chip_long_press_outside() -> void:
	var h = battle.hud
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(2, 2)
	h._input(ev)
	_check(not h.explain_panel.visible, "a press outside closes the explanation")


## The battle menu's Chips page (docs/design/ui.md "The double stack and the Chips page"): the Menu opens, its Chips
## entry shows every chip by cluster with its states and tip, Back returns to the entries, Resume closes.
func _step_chips_page_open() -> void:
	battle._open_menu()


func _step_chips_page() -> void:
	for b in battle.menu.find_children("menu_chips", "Button", true, false):
		_tap_control(b)
		return
	_check(false, "the battle menu has a Chips entry")


func _step_chips_page_check() -> void:
	var m = battle.menu
	_check(m.page == "chips", "the Chips entry opens the Chips page")
	var h = battle.hud
	var missing: Array[String] = []
	for e in h.legend_entries():
		if m.find_child("legend_" + str(e["key"]), true, false) == null:
			missing.append(str(e["key"]))
	_check(missing.is_empty(), "the Chips page has a row for every chip and fixed button (missing %s)" % ", ".join(missing))
	for cl in h.CLUSTERS:
		_check(m.find_child("legend_head_" + cl, true, false) != null, "the Chips page has the %s heading" % cl)
	var fire_row: Node = m.find_child("legend_fire", true, false)
	var txt := ""
	if fire_row != null:
		for l in fire_row.find_children("*", "Label", true, false):
			txt += (l as Label).text + "\n"
	_check(txt.contains("At will") and txt.contains(h.fire_button.tip_body), "the Fire row lists its states and the chip's own tip")


func _step_chips_page_back() -> void:
	var m = battle.menu
	for b in m.find_children("menu_chips_back", "Button", true, false):
		_tap_control(b)
		break
	steps.push_front(func():
		_check(m.page == "main", "Back leaves the Chips page for the entries")
		m.close())


## A tap on a chip of the upper row of the double stack: every chip made applicable (the worst bar) so the bar needs two
## rows, then the first multi-state chip upstairs is tapped and its options open.
func _step_upper_row_tap() -> void:
	var h = battle.hud
	for c in h._chip_order:
		(c as AbilityChip).visible = true
	h._fit_actions()
	_upper_chip = null
	for c in h.chips_up.get_children():
		if c is AbilityChip and (c as Control).visible and h._is_multi(c) and c.ab < 0:
			_upper_chip = c
			break
	_check(h.two_rows and _upper_chip != null, "the stress bar is double stacked (a multi-state chip on the upper row)")


func _step_upper_row_press() -> void:
	if _upper_chip != null:
		_tap_control(_upper_chip)


var _upper_chip: AbilityChip = null


func _step_upper_row_check() -> void:
	var h = battle.hud
	if _upper_chip == null:
		return
	_check(h.opt_panel.visible and h._opt_chip == _upper_chip, "a tap on an upper-row chip (%s) opens its options" % _upper_chip.key)
	_check(_upper_chip.get_parent() == h.chips_up and h.chips_up.get_global_rect().end.y <= h.chips_box.get_global_rect().position.y + 0.5,
		"the chip sits on the row above the bar's own row")
	_tap_control(_upper_chip)   # (the chip again closes the options)


func _step_upper_row_done() -> void:
	var h = battle.hud
	_check(not h.opt_panel.visible, "the chip again closes the options of the upper-row chip")
	battle._selection_changed()   # (the bar goes back to the selection's own chips)


func _step_missile_buttons() -> void:
	_paused_tick = battle.sim.tick
	_check(battle.sim.u_fire[u_arch] == 1, "archers start with fire at will")
	_tap_control(battle.hud.fire_button)   # (opens the options popover; _step_opt_row taps the other row)


func _step_missile_skirm() -> void:
	_tap_control(battle.hud.skirm_button)


## A multi-state chip's tap opens its options popover (docs/design/ui.md "Chip options"): tap the row that is not the
## current state (every chip this test presses is a two-state toggle), which sends the order the old tap sent.
func _step_opt_row() -> void:
	var h = battle.hud
	_check(h.opt_panel.visible and not h.explain_panel.visible, "the chip tap opened its options popover")
	var tapped := false
	for r in h.opt_box.get_children():
		if not r.current:
			_tap_control(r)
			tapped = true
			break
	_check(tapped, "the options popover has a row that is not the current state")


func _step_check_missile_pending() -> void:
	var ov := battle.overlay
	_check(ov._v(u_arch, "fire") == 0 and battle.sim.u_fire[u_arch] == 1,
		"fire button: hold fire shown at once, sim unchanged until the tick")
	_check(battle.hud.fire_button.text.ends_with("hold"), "fire button reads hold (%s)" % battle.hud.fire_button.text)
	_check(ov._v(u_arch, "skirm") != battle.sim.u_skirm[u_arch], "skirmish button toggles skirmish mode (pending)")


func _step_shoot_enemy() -> void:
	_no_double_tap()
	var sim := battle.sim
	_focus(sim.u_cx[u_enemy], sim.u_cy[u_enemy])
	var p := _unit_screen(u_enemy)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_check_shoot_pending() -> void:
	var ov := battle.overlay
	_check(ov._v(u_arch, "order") == BattleSim.O_ATTACK and ov._v(u_arch, "target") == u_enemy,
		"tapping an enemy orders the archers to shoot it")
	_predicted = {u_arch: {}}
	for k in ["order", "target", "fire", "skirm", "run"]:
		_predicted[u_arch][k] = ov._v(u_arch, k)


func _step_check_missile_handover() -> void:
	if not _handover(u_arch, ["order", "target", "fire", "skirm", "run"], "fire/skirmish/shoot"):
		steps.push_front(_step_check_missile_handover)


func _step_group_cav() -> void:
	_tap_control(battle.hud.group_buttons["horse"])


func _step_withdraw_button() -> void:
	_check(_sel_set() == [u_cav], "Horse selects the cavalry (%s)" % str(_sel_set()))
	_paused_tick = battle.sim.tick
	_tap_control(battle.hud.withdraw_button)


## (2026-10-27) Withdraw asks to confirm in a popover above the button: the first tap only opens it.
func _step_withdraw_confirm() -> void:
	_check(battle.hud.confirm_panel.visible, "Withdraw opens its confirmation popover")
	_check(battle.overlay._v(u_cav, "order") != BattleSim.O_WITHDRAW, "the first tap on Withdraw orders nothing yet")
	_tap_control(battle.hud.confirm_ok)


func _step_check_withdraw_pending() -> void:
	var ov := battle.overlay
	_check(ov._v(u_cav, "order") == BattleSim.O_WITHDRAW and battle.sim.u_order[u_cav] != BattleSim.O_WITHDRAW,
		"withdraw button: withdrawal drawn at once while paused")
	_check(ov._v(u_cav, "dy") == battle.sim.field_h, "withdrawal heads for the own (bottom) map edge")


var _seq_before_army := 0


func _step_withdraw_army_first() -> void:
	_seq_before_army = battle.sim._order_seq
	_tap_control(battle.hud.withdraw_all_button)


func _step_check_withdraw_army_confirm() -> void:
	_check(battle.sim._order_seq == _seq_before_army, "first tap on Withdraw army only asks to confirm")
	_check(battle.hud.confirm_panel.visible and battle.hud.confirm_ok.visible, "button asks for confirmation (the popover is open)")


func _step_withdraw_army_second() -> void:
	_tap_control(battle.hud.confirm_ok)  # (2026-10-27) the popover's Withdraw army row confirms


func _step_check_withdraw_army_pending() -> void:
	var ov := battle.overlay
	var all := true
	_predicted = {}
	for u in _ready_player_units([UT.CLS_INF, UT.CLS_PIKE, UT.CLS_MISSILE, UT.CLS_CAV]):
		if ov._v(u, "order") != BattleSim.O_WITHDRAW:
			all = false
		_predicted[u] = {}
		for k in ["order", "target", "run", "dx", "dy", "dface"]:
			_predicted[u][k] = ov._v(u, k)
	_check(all, "the popover's Withdraw army confirms: the whole army withdraws (drawn while paused)")


func _step_check_withdraw_handover() -> void:
	if battle.sim.tick <= _paused_tick:
		steps.push_front(_step_check_withdraw_handover)
		return
	for u in _predicted:
		_handover(u, ["order", "target", "run", "dx", "dy", "dface"], "withdraw unit %d" % u)


func _step_check_touch_targets() -> void:
	var small := []
	var hud := battle.hud
	var buttons: Array = [hud.run_button, hud.halt_button, hud.fire_button, hud.skirm_button,
		hud.withdraw_button, hud.withdraw_all_button, hud.add_button]
	for k in hud.group_buttons:
		buttons.append(hud.group_buttons[k])   # (a phone's compact segments: 30 wide, see Hud's group capsule)
	# Logical px; on a phone one is 0.88 CSS px (game/ui_scale.gd), so 40 is
	# ~35 CSS px, ~7 mm.
	for b in buttons:
		var sz: Vector2 = (b as Control).get_combined_minimum_size()
		if sz.y < 40 or sz.x < 50:
			small.append((b as Button).text)
	_check(small.is_empty(), "buttons are at least 50x40 logical px (%s)" % str(small))
	var ct: String = hud.card_text(u_arch)
	_check(ct.find("ammo") >= 0, "missile unit card shows ammunition (%s)" % ct.replace("\n", " | "))


# ---- unit book ----

var _book_seq := 0
var _book_sel: Array = []
var _lp_t0 := 0
var _lp_pos := Vector2.ZERO


func _step_book_open_running() -> void:
	_check(not battle.paused, "battle running before opening the book")
	_tap_control(battle.hud.book_button)


func _step_check_book_open_running() -> void:
	_check(battle.hud.book.visible, "Units button opens the unit book")
	_check(battle.paused, "opening the book pauses the battle")


func _step_book_next() -> void:
	_book_seq = battle.hud.book.current
	_tap_control(battle.hud.book.next_button)


func _step_check_book_next() -> void:
	var b = battle.hud.book
	_check(b.current == b.next_page(_book_seq, 1) and b.current != _book_seq and b.entry.unit_type == b.current,
		"Next shows the next unit type (%d -> %d)" % [_book_seq, b.current])
	# The last pages are Terrain, Settlements and Heroes and agents: Prev
	# from the first page wraps to Heroes, then Settlements, then Terrain.
	steps.push_front(_step_check_book_terrain)
	steps.push_front(_step_check_book_heroes)
	b.show_type(0)
	_tap_control(b.prev_button)


func _step_check_book_heroes() -> void:
	var b = battle.hud.book
	_check(b.current == UT.count() + 2 and b.terrain_page.visible and not b.entry.visible
		and b.terrain_text.text.find("HEROES") >= 0,
		"Prev from the first page shows the Heroes and agents page")
	_tap_control(b.prev_button)


func _step_check_book_terrain() -> void:
	var b = battle.hud.book
	_check(b.current == UT.count() + 1 and b.terrain_page.visible and not b.entry.visible
		and b.terrain_text.text.find("SETTLEMENTS") >= 0 and b.terrain_text.text.find("Gates") >= 0,
		"Prev from the first page shows the Settlements and sieges page")
	_tap_control(b.prev_button)
	_check(b.current == UT.count() and b.terrain_page.visible
		and b.terrain_text.text.find("contour") >= 0 and b.terrain_text.text.find("+0.8%") >= 0
		and b.terrain_text.text.find("WOODS") >= 0,
		"Prev again shows the Terrain page with the rules, numbers and woods")
	b.show_type(1)


func _step_book_close() -> void:
	_tap_control(battle.hud.book.close_button)


func _step_check_book_closed_running() -> void:
	_check(not battle.hud.book.visible, "Close hides the book")
	_check(not battle.paused, "closing restores the running state")


func _step_book_open_paused() -> void:
	battle._toggle_pause()
	_tap_control(battle.hud.book_button)


func _step_check_book_closed_paused() -> void:
	_check(not battle.hud.book.visible and battle.paused, "a battle paused before the book stays paused after it")
	battle._toggle_pause()


func _step_long_press_down() -> void:
	_no_double_tap()
	_book_seq = battle.sim._order_seq
	_book_sel = _sel_set()
	var card: Control = battle.hud._cards[u_pike]
	_lp_pos = _vp_to_window(card.get_global_rect().get_center())
	_lp_t0 = Time.get_ticks_msec()
	_touch(0, _lp_pos, true)


func _step_long_press_wait() -> void:
	if Time.get_ticks_msec() - _lp_t0 < 700:
		steps.push_front(_step_long_press_wait)


func _step_long_press_up() -> void:
	_touch(0, _lp_pos, false)


func _step_check_long_press() -> void:
	var b = battle.hud.book
	_check(b.visible and b.current == battle.sim.u_type[u_pike],
		"long press on a card opens that unit type's page (page %d)" % b.current)
	_check(battle.sim._order_seq == _book_seq, "long press issues no order")
	_check(_sel_set() == _book_sel, "long press does not change the selection (%s, was %s)" % [str(_sel_set()), str(_book_sel)])
	_check(int(battle._input_counts.get("book_open_card", 0)) >= 1, "book opens counted for telemetry")


func _step_tap_card_after_book() -> void:
	battle._select(-1)
	_tap_control(battle.hud._cards[u_pike])


func _step_check_tap_card_after_book() -> void:
	_check(battle.selected == u_pike, "a normal tap on the card still selects (selected=%d)" % battle.selected)
	_check(not battle.hud.book.visible, "a normal tap does not open the book")


func _step_right_click_card() -> void:
	_book_seq = battle.sim._order_seq
	var card: Control = battle.hud._cards[u_arch]
	var p := _vp_to_window(card.get_global_rect().get_center())
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = p
		e.global_position = p
		Input.parse_input_event(e)


func _step_check_right_click() -> void:
	var b = battle.hud.book
	_check(b.visible and b.current == battle.sim.u_type[u_arch], "right click on a card opens its page")
	_check(battle.sim._order_seq == _book_seq and battle.selected == u_pike, "right click issues no order and keeps the selection")


var _menu: Control = null


func _step_menu_book_open() -> void:
	battle.queue_free()
	_menu = (load("res://game/main.gd") as GDScript).new()
	root.add_child(_menu)
	steps.push_front(_step_menu_book_tap)
	steps.push_front(_step_menu_scroll)
	steps.push_front(_step_menu_options)


func _step_menu_options() -> void:
	_menu.show_page("options")   # (the Unit book and Controls buttons live on the Options page)


## (The Options page is rows now and longer than the window: bring the Help buttons into view before tapping them.)
func _step_menu_scroll() -> void:
	for b in _menu.find_children("home_unit_book", "Button", true, false):
		var sc: Node = b.get_parent()
		while sc != null and not (sc is ScrollContainer):
			sc = sc.get_parent()
		if sc != null:
			(sc as ScrollContainer).ensure_control_visible(b)


func _step_menu_book_tap() -> void:
	for b in _menu.find_children("home_unit_book", "Button", true, false):
		_tap_control(b)
		return
	_check(false, "menu has a Unit book button")


func _step_check_menu_book() -> void:
	var book = _menu.book
	_check(book.visible, "Unit book button on the menu opens the book")
	_check(book.entry.unit_type >= 0, "the book shows a page")
	steps.push_front(_step_check_menu_book_closed)
	_tap_control(book.close_button)


func _step_check_menu_book_closed() -> void:
	_check(not _menu.book.visible, "Close hides the menu's book")
	steps.push_front(_step_terrain_cycle_check)
	steps.push_front(_step_terrain_cycle)
	steps.push_front(_step_menu_sandbox_check)
	steps.push_front(_step_menu_sandbox)
	steps.push_front(_step_menu_battles)
	steps.push_front(_step_menu_controls_check)
	steps.push_front(_step_menu_controls)


func _step_menu_controls() -> void:
	for b in _menu.find_children("home_controls", "Button", true, false):
		_tap_control(b)
		return
	_check(false, "menu has a Controls button")


func _step_menu_controls_check() -> void:
	_check(_menu.controls.visible, "Controls opens from the main menu")
	_check(_menu.controls.find_children("*", "Label", true, false).size() > 60, "the Controls page lists the bindings")
	_tap_control(_menu.controls.close_button)


func _step_menu_battles() -> void:
	_menu.show_page("battles")   # (Battle sandbox is on the Battles page)


func _step_menu_sandbox() -> void:
	_check(not _menu.controls.visible, "Close hides the Controls page")
	for b in _menu.find_children("home_sandbox", "Button", true, false):
		_tap_control(b)
		return


func _step_menu_sandbox_check() -> void:
	_check(_menu.page == "sandbox", "Battle sandbox opens the sandbox page")


# ---- terrain (menu) ----

const Terrain := preload("res://sim/terrain.gd")
var _terrain_taps := 0
var _replay_hash := 0
var _replay_seed := -1


func _menu_button(prefix: String) -> Button:
	for b in _menu.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(prefix):
			return b
	return null


func _step_terrain_cycle() -> void:
	var b := _menu_button("Terrain:")
	_check(b != null and b.text == "Terrain: random", "menu has a Terrain button, random by default (%s)" % (b.text if b else "none"))
	_check(_menu_button("Replay") != null and _menu_button("Replay").disabled, "Replay is disabled before any battle")
	_tap_control(b)


func _step_terrain_cycle_check() -> void:
	_terrain_taps += 1
	var b := _menu_button("Terrain:")
	var want: Array[String] = ["", "Terrain: flat", "Terrain: rolling", "Terrain: ridge"]
	_check(b.text == want[_terrain_taps], "Terrain button cycles (%s, want %s)" % [b.text, want[_terrain_taps]])
	if _terrain_taps < 3:
		steps.push_front(_step_terrain_cycle_check)
		_tap_control(b)
	else:
		steps.push_front(_step_terrain_battle_check)
		_tap_control(_menu_button("Small skirmish"))


func _step_terrain_battle_check() -> void:
	var b = _menu._battle
	_check(b != null, "a battle started from the menu")
	if b == null:
		return
	_check(b.sim.ter_on == 1 and int(b.sim.ter_info["kind"]) == Terrain.K_RIDGE,
		"the battle has the chosen terrain (ridge): on %d kind %s" % [b.sim.ter_on, str(b.sim.ter_info.get("kind"))])
	_replay_hash = b.sim.ter_hash
	_replay_seed = b.seed_value
	steps.push_front(_step_terrain_replay)
	b.hud.menu_pressed.emit()


func _step_terrain_replay() -> void:
	_check(_menu._battle == null and _menu._menu.visible, "Menu returns to the start screen")
	var r := _menu_button("Replay")
	_check(r != null and not r.disabled and r.text.find(str(_replay_seed)) >= 0,
		"Replay shows the last seed (%s)" % (r.text if r else "none"))
	steps.push_front(_step_terrain_replay_check)
	_tap_control(r)


func _step_terrain_replay_check() -> void:
	var b = _menu._battle
	_check(b != null and b.seed_value == _replay_seed and b.sim.ter_hash == _replay_hash
		and b.scenario_id == "skirmish", "Replay restarts the same battle with the same seed and ground")
	if b != null:
		b.hud.menu_pressed.emit()


# ---- artillery ----

var u_bolt := -1
var u_stone := -1
var u_art_enemy := -1


func _step_art_start() -> void:
	if is_instance_valid(_menu):
		_menu.queue_free()
	battle = Battle.new()
	battle.scenario_id = "battle_2000"
	battle.seed_value = 7
	root.add_child(battle)


func _step_art_find() -> void:
	var sim := battle.sim
	for u in sim.n_units:
		if sim.u_side[u] == 0 and sim.u_type[u] == UT.BOLT:
			u_bolt = u
		elif sim.u_side[u] == 0 and sim.u_type[u] == UT.STONE:
			u_stone = u
		elif sim.u_side[u] == 1 and sim.u_type[u] == UT.HEAVY and u_art_enemy < 0:
			u_art_enemy = u
	_check(u_bolt >= 0 and u_stone >= 0 and u_art_enemy >= 0,
		"battle_2000 has player bolt and stone throwers (%d %d)" % [u_bolt, u_stone])
	if not battle.paused:
		battle._toggle_pause()
	_paused_tick = battle.sim.tick


func _step_group_missile_art() -> void:
	_tap_control(battle.hud.group_buttons["skirmish"])


func _step_check_group_missile_art() -> void:
	var want := _ready_group_units("skirmish")
	_check(_sel_set() == want, "Skirm selects skirmishers and missile troops (%s vs %s)" % [str(_sel_set()), str(want)])
	_check(battle.hud.skirm_button.visible, "Skirmish shown for the archers in the group")
	battle._select_group("guns")
	var gwant := _ready_group_units("guns")
	_check(_sel_set() == gwant and not gwant.is_empty(), "Guns selects the artillery (%s vs %s)" % [str(_sel_set()), str(gwant)])
	_check(battle.hud.deploy_button.visible, "Deploy button shown when batteries are selected")


func _step_art_card() -> void:
	_no_double_tap()
	battle._select(-1)
	_tap_control(battle.hud._cards[u_bolt])


func _step_check_art_card() -> void:
	var hud := battle.hud
	_check(battle.selected == u_bolt and battle.selection.size() == 1, "tapping the battery card selects it")
	_check(hud.deploy_button.visible and hud.deploy_button.text == "Deploy: on",
		"Deploy button reads on for a set-up battery (%s)" % hud.deploy_button.text)
	_check(hud.fire_button.visible and not hud.skirm_button.visible and not hud.run_button.visible,
		"battery alone: Fire shown, Skirmish and Run hidden")
	var ct: String = hud.card_text(u_bolt)
	_check(ct.find("eng 4/4") >= 0 and ct.find("shots") >= 0 and ct.find("Ready") >= 0,
		"battery card shows engines, shots and Ready (%s)" % ct.replace("\n", " | "))
	var sz: Vector2 = hud.deploy_button.get_combined_minimum_size()
	_check(sz.x >= 50 and sz.y >= 40, "Deploy button is a usable touch target (%s)" % str(sz))


func _step_art_deploy_tap() -> void:
	_paused_tick = battle.sim.tick
	_tap_control(battle.hud.deploy_button)


func _step_check_art_deploy_pending() -> void:
	var ov := battle.overlay
	_check(battle.sim.tick == _paused_tick, "deploy toggled while paused (no tick)")
	_check(ov._v(u_bolt, "deploy") == 0 and battle.sim.u_deploy[u_bolt] == 1,
		"Deploy button: pack up shown at once, sim unchanged until the tick")
	_check(battle.hud.deploy_button.text == "Deploy: off", "button now reads off (%s)" % battle.hud.deploy_button.text)


func _step_art_shoot() -> void:
	_no_double_tap()
	var sim := battle.sim
	_focus(sim.u_cx[u_art_enemy], sim.u_cy[u_art_enemy])
	# Its marker, not its body: in battle_2000's second line the marker of
	# the unit behind floats over this unit's centre and markers pick first.
	# (marker_screen: the marker where every view draws it; a world offset north is not screen-up in a turned 3D view)
	var p := _vp_to_window(battle.marker_screen(u_art_enemy))
	_touch(0, p, true)
	_touch(0, p, false)


func _step_check_art_shoot_pending() -> void:
	var ov := battle.overlay
	_check(ov._v(u_bolt, "order") == BattleSim.O_ATTACK and ov._v(u_bolt, "target") == u_art_enemy,
		"tapping an enemy orders the battery to shoot it (pending; order %d target %d, wanted %d)" % [
			ov._v(u_bolt, "order"), ov._v(u_bolt, "target"), u_art_enemy])
	_check(ov._v(u_bolt, "run") == 0, "a battery never runs")
	_predicted = {u_bolt: {}}
	for k in ["order", "target", "deploy", "run", "fire"]:
		_predicted[u_bolt][k] = ov._v(u_bolt, k)


var _depl_before := -1


func _step_check_art_handover() -> void:
	if not _handover(u_bolt, ["order", "target", "deploy", "run", "fire"], "battery deploy/shoot"):
		steps.push_front(_step_check_art_handover)
		return
	_depl_before = battle.sim.u_depl[u_bolt]
	_paused_tick = battle.sim.tick


func _step_check_art_packing() -> void:
	var sim := battle.sim
	if sim.tick < _paused_tick + 3:
		steps.push_front(_step_check_art_packing)
		return
	_check(sim.u_depl[u_bolt] < _depl_before, "the battery is packing up (%d -> %d)" % [_depl_before, sim.u_depl[u_bolt]])


# ---- compact cards ----

var _cards_win_size := Vector2i.ZERO


func _step_cards_start() -> void:
	battle.queue_free()
	battle = Battle.new()
	battle.scenario_id = "battle_4000"
	battle.seed_value = 7
	root.add_child(battle)
	_cards_win_size = root.content_scale_size


## The phone's logical size: 780 x 360 CSS px at 0.88 CSS px per logical px.
func _step_cards_phone() -> void:
	root.content_scale_size = Vector2i(886, 409)
	if not battle.paused:
		battle._toggle_pause()


func _cards_on_screen() -> Array:
	var vis := root.get_visible_rect()
	var rows := {}
	var off := 0
	for u in battle.hud._cards:
		var r: Rect2 = (battle.hud._cards[u] as Control).get_global_rect()
		rows[int(r.position.y)] = true
		if not vis.encloses(r):
			off += 1
	return [rows.size(), off, battle.hud._cards.size()]


func _step_cards_check_phone() -> void:
	var c := _cards_on_screen()
	_check(c[2] >= 20 and c[1] == 0 and c[0] <= 2,
		"phone: all %d cards on screen, no scrolling, in %d rows (%d off screen)" % [c[2], c[0], c[1]])
	var bottom: float = battle.hud.bottom_height()
	_check(bottom <= 409 * 0.36, "phone: the bottom HUD takes %.0f of 409 logical px" % bottom)


var _last_card := -1


func _step_cards_tap_last() -> void:
	for u in battle.hud._cards:
		_last_card = u
	_tap_control(battle.hud._cards[_last_card])


func _step_cards_check_tap() -> void:
	_check(battle.selected == _last_card and battle.hud._faces[_last_card].selected,
		"tapping the last (narrow) card selects that unit (%d, selected %d)" % [_last_card, battle.selected])


func _step_cards_desktop() -> void:
	root.content_scale_size = Vector2i(2341, 1317)


func _step_cards_check_desktop() -> void:
	var c := _cards_on_screen()
	_check(c[1] == 0 and c[0] == 1, "desktop: all %d cards in %d row" % [c[2], c[0]])
	_check(not battle.hud._faces[_last_card].narrow, "desktop cards show names")


func _step_cards_restore() -> void:
	root.content_scale_size = _cards_win_size


# ---- battle controls ----

var _bc: Array[int] = []   # player units of the skirmish
var _bc_pending0 := 0
var _bc_paused0 := false
var _three := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]


func _mouse(pos: Vector2, pressed: bool, mods: Dictionary = {}, btn: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = btn
	e.pressed = pressed
	e.position = _vp_to_window(pos)
	e.global_position = e.position
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and btn == MOUSE_BUTTON_LEFT else 0
	e.shift_pressed = mods.get("shift", false)
	e.alt_pressed = mods.get("alt", false)
	Input.parse_input_event(e)


func _mouse_move(pos: Vector2, rel: Vector2, mods: Dictionary = {}) -> void:
	var e := InputEventMouseMotion.new()
	e.position = _vp_to_window(pos)
	e.global_position = e.position
	e.relative = rel
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	e.alt_pressed = mods.get("alt", false)
	Input.parse_input_event(e)


func _key(code: Key, mods: Dictionary = {}) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		e.ctrl_pressed = mods.get("ctrl", false)
		e.shift_pressed = mods.get("shift", false)
		e.alt_pressed = mods.get("alt", false)
		Input.parse_input_event(e)


func _marker_screen(u: int) -> Vector2:
	return battle.marker_screen(u)


func _pending_moves() -> int:
	var n := 0
	for o in battle.sim.pending_orders:
		if int(o["type"]) == BattleSim.ORDER_MOVE:
			n += 1
	return n


func _step_bc_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.scenario_id = "battle_2000"
	battle.seed_value = 11
	root.add_child(battle)


func _step_bc_marker_click() -> void:
	battle._toggle_pause()
	_bc.clear()
	for u in battle.sim.n_units:
		if battle.sim.u_side[u] == 0 and battle.sim.u_cls[u] == UT.CLS_INF:
			_bc.append(u)
	battle.camera.zoom = Vector2(0.35, 0.35)
	_focus(battle.sim.u_cx[_bc[0]], battle.sim.u_cy[_bc[0]])
	battle._select(-1)
	_no_double_tap()
	var p := _marker_screen(_bc[0])
	_mouse(p, true)
	_mouse(p, false)


func _step_bc_check_marker() -> void:
	_check(battle.selection == [_bc[0]], "clicking a unit's symbol marker selects it (%s)" % str(battle.selection))


func _step_bc_shift_click() -> void:
	_no_double_tap()
	var p := _marker_screen(_bc[1])
	_mouse(p, true, {"shift": true})
	_mouse(p, false, {"shift": true})


func _step_bc_check_shift() -> void:
	_check(battle.selection.has(_bc[0]) and battle.selection.has(_bc[1]), "Shift+click adds a unit on the field (%s)" % str(battle.selection))


func _step_bc_shift_card() -> void:
	_no_double_tap()
	var card: Control = battle.hud._cards[_bc[2]]
	var p := card.get_global_rect().get_center()
	_mouse(p, true, {"shift": true})
	_mouse(p, false, {"shift": true})


func _step_bc_check_shift_card() -> void:
	_check(battle.selection.size() == 3 and battle.selection.has(_bc[2]), "Shift+click on a card adds it (%s)" % str(battle.selection))


func _step_bc_deselect() -> void:
	_tap_control(battle.hud.deselect_button)


func _step_bc_check_deselect() -> void:
	_check(battle.selection.is_empty(), "the None (deselect) button clears the selection")


func _step_bc_keys() -> void:
	_bc_paused0 = battle.paused
	_key(KEY_SPACE)
	_key(KEY_2, {"alt": true})


func _step_bc_check_keys() -> void:
	_check(battle.paused != _bc_paused0, "Space toggles pause")
	_check(battle.selection.size() >= 3, "Alt+2 selects the infantry (%d)" % battle.selection.size())
	_key(KEY_SPACE)
	_key(KEY_ESCAPE)


# ---- control groups ----

func _cg_pick(us: Array[int]) -> void:
	battle.selection.clear()
	battle.selection.append_array(us)
	battle.selected = us[0] if not us.is_empty() else -1
	battle._selection_changed()


var _cgu: Array[int] = []   # eight player units of any kind


func _step_cg_assign() -> void:
	_cgu.clear()
	for u in battle.sim.n_units:
		if battle.sim.u_side[u] == 0 and _cgu.size() < 8:
			_cgu.append(u)
	battle.control_groups.clear()
	battle._cg_sync(true)
	_cg_pick([_cgu[0], _cgu[1], _cgu[2]])
	_key(KEY_3, {"ctrl": true})


func _step_cg_check_assign() -> void:
	var g: Array = battle.control_groups.get(3, [])
	_check(g == [_cgu[0], _cgu[1], _cgu[2]], "Ctrl+3 makes the selection group 3 (%s)" % str(g))
	_check(battle.hud.group_chips[3].visible and not battle.hud.group_chips[2].visible, "group 3 has a chip, group 2 none")
	_check(battle.hud._faces[_cgu[1]].group_text == "3" and battle.overlay.group_tags.get(_cgu[1], "") == "3", "the unit's card and marker carry the badge 3")
	_check(battle.hud.lit_group() == 3 and battle.hud.group_chips[3].button_pressed, "the chip is lit while the selection equals the group")
	_cg_pick([_cgu[3]])
	_key(KEY_3, {"ctrl": true})
	steps.push_front(_step_cg_replace_check)


func _step_cg_replace_check() -> void:
	_check(battle.control_groups.get(3, []) == [_cgu[3]], "Ctrl+digit replaces the group (%s)" % str(battle.control_groups.get(3, [])))
	_cg_pick([_cgu[0], _cgu[1], _cgu[2]])
	_key(KEY_3, {"ctrl": true})


func _step_cg_select() -> void:
	battle._select(-1)
	battle.camera.position += Vector2(900, 0)
	_key(KEY_3)


func _step_cg_check_select() -> void:
	_check(battle.selection == [_cgu[0], _cgu[1], _cgu[2]], "the digit selects the group (%s)" % str(battle.selection))


func _step_cg_again() -> void:
	battle.camera.position += Vector2(900, 0)
	_key(KEY_3)   # (the same digit again, well within 0.4 s)


func _step_cg_check_centre() -> void:
	var want := BoardView.to_board(battle._cg_centre([_cgu[0], _cgu[1], _cgu[2]]))
	_check(battle.camera.position.distance_to(want) < 1.0 and battle.selection.size() == 3,
		"the digit again centres the camera on the group, the selection stays (%s, want %s)" % [str(battle.camera.position), str(want)])


func _step_cg_add() -> void:
	_cg_pick([_cgu[4]])
	_key(KEY_3, {"shift": true})


func _step_cg_check_add() -> void:
	_check(battle.control_groups.get(3, []) == [_cgu[0], _cgu[1], _cgu[2], _cgu[4]], "Shift+digit adds the selection (%s)" % str(battle.control_groups.get(3, [])))
	_check(battle.selection == [_cgu[4]], "adding to a group leaves the selection alone")


func _step_cg_dead() -> void:
	battle.sim.u_state[_cgu[0]] = BattleSim.U_DESTROYED
	battle._cg_sync()
	_check(not (battle.control_groups.get(3, []) as Array).has(_cgu[0]) and battle.hud._faces[_cgu[0]].group_text == "",
		"a destroyed unit drops out of its group and loses its badge")
	battle.sim.u_state[_cgu[0]] = BattleSim.U_READY
	battle._select(-1)


func _step_cg_settle() -> void:
	pass   # (a frame for the bar to lay out the chips before the tap)


func _step_cg_chip_tap() -> void:
	battle._cg_last_ms = -100000   # (the steps run in a few frames: forget the digit presses, which would make this tap an "again")
	_tap_control(battle.hud.group_chips[3])


func _step_cg_check_chip_tap() -> void:
	_check(battle.selection == [_cgu[1], _cgu[2], _cgu[4]], "a tap on the group chip selects the group (%s)" % str(battle.selection))
	_cg_pick([_cgu[5]])


func _step_cg_hold() -> void:
	_long_press_control(battle.hud.group_chips[3])


func _step_cg_check_hold() -> void:
	var h = battle.hud
	_check(h.opt_panel.visible and h.opt_box.has_node("grp_set") and h.opt_box.has_node("grp_add") and h.opt_box.has_node("grp_clear"),
		"a long press on a group chip opens Set to selection / Add selection / Clear")
	_check(battle.selection == [_cgu[5]], "the long press did not select the group")


func _step_cg_row() -> void:
	_tap_control(battle.hud.opt_box.get_node("grp_set"))


func _step_cg_check_row() -> void:
	_check(battle.control_groups.get(3, []) == [_cgu[5]] and not battle.hud.opt_panel.visible, "Set to selection from the chip's options (%s)" % str(battle.control_groups.get(3, [])))
	battle.hud._open_group_options(battle.hud.group_chips[3])
	battle.hud.opt_box.get_node("grp_clear").pressed.emit()
	_check(not battle.control_groups.has(3) and not battle.hud.group_chips[3].visible, "Clear removes the group and its chip")


func _step_cg_plus() -> void:
	_cg_pick([_cgu[6], _cgu[7]])
	if battle.hud.group_plus.visible:
		_tap_control(battle.hud.group_plus)
	else:
		battle._group_new()   # (a desktop-width bar has no + chip; the keys make groups)


func _step_cg_check_plus() -> void:
	_check(battle.control_groups.get(1, []) == [_cgu[6], _cgu[7]], "+ makes the next free group from the selection (%s)" % str(battle.control_groups))


func _step_cg_done() -> void:
	battle.control_groups.clear()
	battle._cg_sync(true)
	battle._select(-1)


# ---- speed slider ----

var _sp_cam := Vector2.ZERO


## Window position of the slider's handle centre at quarter-step q.
func _sp_pos(q: int) -> Vector2:
	var sl: HSlider = battle.hud.speed_slider
	var r := sl.get_global_rect()
	var g := float(sl.get_theme_icon("grabber").get_width())
	var x := r.position.x + g / 2.0 + (q - sl.min_value) / (sl.max_value - sl.min_value) * (r.size.x - g)
	return _vp_to_window(Vector2(x, r.get_center().y))


func _step_sp_open() -> void:
	battle.speed_q = 4
	battle._update_speed_text()
	_tap_control(battle.hud.speed_button)


func _step_sp_check_open() -> void:
	var hud = battle.hud
	_check(hud.speed_panel.visible, "the speed button opens the speed slider")
	_check(hud.speed_value.text == "1x" and int(hud.speed_slider.value) == 4,
		"the slider starts at the speed in force (%s)" % hud.speed_value.text)
	var gs: Vector2 = hud.speed_slider.get_theme_icon("grabber").get_size()
	_check(gs.x >= 28 and hud.speed_slider.get_combined_minimum_size().y >= 36,
		"the slider handle is touch-sized (%s)" % str(gs))


func _step_sp_drag_down() -> void:
	_sp_cam = battle.camera.position
	_no_double_tap()
	_touch(0, _sp_pos(4), true)


func _step_sp_drag_move() -> void:
	_drag(0, _sp_pos(6), _sp_pos(6) - _sp_pos(4))
	_drag(0, _sp_pos(9), _sp_pos(9) - _sp_pos(6))


func _step_sp_check_dragging() -> void:
	var hud = battle.hud
	_check(hud.speed_value.text == "2x", "dragging the slider snaps to 2x and shows it live (%s)" % hud.speed_value.text)
	_check(battle.camera.position == _sp_cam, "dragging the slider does not pan the map")


func _step_sp_drag_up() -> void:
	_touch(0, _sp_pos(9), false)


func _step_sp_check_applied() -> void:
	_check(battle.speed_q == 8, "releasing the slider applies 2x solo (q %d)" % battle.speed_q)
	_check(battle.hud.speed_button.text == "2x", "the speed button shows 2x (%s)" % battle.hud.speed_button.text)
	_check(battle.camera.position == _sp_cam, "the map did not move")
	_key(KEY_EQUAL)


func _step_sp_keys() -> void:
	_check(battle.speed_q == 16, "+ goes to the next offered speed, 4x (q %d)" % battle.speed_q)
	_check(int(battle.hud.speed_slider.value) == 16 and battle.hud.speed_value.text == "4x",
		"the slider follows the keys (%s)" % battle.hud.speed_value.text)
	_key(KEY_MINUS)
	_key(KEY_MINUS)


func _step_sp_check_keys() -> void:
	_check(battle.speed_q == 4, "- twice: 4x -> 2x -> 1x (q %d)" % battle.speed_q)


func _step_sp_close() -> void:
	# A tap on the map outside the popover closes it.
	_no_double_tap()
	var p := _vp_to_window(Vector2(battle.get_viewport().get_visible_rect().size.x * 0.3,
		battle.get_viewport().get_visible_rect().size.y * 0.5))
	_touch(0, p, true)
	_touch(0, p, false)


func _step_sp_check_closed() -> void:
	_check(not battle.hud.speed_panel.visible, "a tap outside closes the speed slider")
	battle._select(-1)


func _step_bc_controls_open() -> void:
	_check(battle.selection.is_empty(), "Escape deselects")
	battle._set_paused(false)
	_tap_control(battle.hud.controls_button)


func _step_bc_controls_check() -> void:
	_check(battle.hud.controls.visible and battle.paused, "Keys opens the controls page and pauses")
	_tap_control(battle.hud.controls.close_button)


func _step_bc_controls_closed() -> void:
	_check(not battle.hud.controls.visible and not battle.paused, "closing the controls page restores the pause state")
	battle._set_paused(true)
	battle._select_group("all")
	_bc_pending0 = _pending_moves()


func _three_at(c: Vector2) -> void:
	_three = [c + Vector2(-60, 0), c + Vector2(60, 0), c + Vector2(0, 50)]


func _step_bc_three_pinch() -> void:
	# Three fingers down then barely moving: nothing happens.
	_three_at(get_root().get_visible_rect().size * 0.5)
	for i in 3:
		_touch(i, _vp_to_window(_three[i]), true)


func _step_bc_three_pinch_move() -> void:
	for i in 3:
		_drag(i, _vp_to_window(_three[i] + Vector2(6, 0)), Vector2(6, 0))


func _step_bc_three_pinch_up() -> void:
	_check(battle.overlay.ghosts.is_empty(), "a tiny three-finger movement shows no ghost")
	for i in 3:
		_touch(i, _vp_to_window(_three[i] + Vector2(6, 0)), false)


func _step_bc_check_three_pinch() -> void:
	_check(_pending_moves() == _bc_pending0, "and issues no orders")


func _step_bc_three_down() -> void:
	_three_at(get_root().get_visible_rect().size * 0.5)
	for i in 3:
		_touch(i, _vp_to_window(_three[i]), true)


func _step_bc_three_move() -> void:
	# Move up 80 px and twist about 20 degrees, in a few steps.
	var c: Vector2 = (_three[0] + _three[1] + _three[2]) / 3.0
	for k in range(1, 5):
		for i in 3:
			var p: Vector2 = c + ((_three[i] as Vector2) - c).rotated(deg_to_rad(5.0 * k)) + Vector2(0, -20.0 * k)
			_drag(i, _vp_to_window(p), Vector2.ZERO)


func _step_bc_check_three_ghost() -> void:
	_check(battle.overlay.ghosts.size() == battle.selection.size(), "three-finger drag shows a ghost per unit (%d)" % battle.overlay.ghosts.size())
	_check(battle.overlay.ghost_hint.contains("turn"), "the twist turns the group (%s)" % battle.overlay.ghost_hint)


func _step_bc_three_up() -> void:
	_touch(2, _vp_to_window(_three[2]), false)
	_touch(1, _vp_to_window(_three[1]), false)
	_touch(0, _vp_to_window(_three[0]), false)


func _step_bc_check_three_orders() -> void:
	var n := _pending_moves() - _bc_pending0
	_check(n == battle.selection.size(), "lifting a finger places the group: %d move orders" % n)
	# Each unit turned by the same angle.
	var ok := true
	var turn := -1
	for o in battle.sim.pending_orders:
		if int(o["type"]) != BattleSim.ORDER_MOVE:
			continue
		var u: int = o["unit"]
		var t: int = (int(o["facing"]) - battle.sim.u_face[u]) & 1023
		if turn < 0:
			turn = t
		elif t != turn:
			ok = false
	_check(ok and turn > 20 and turn < 120, "every unit turned by the same angle (%d/1024)" % turn)
	_bc_pending0 = _pending_moves()


func _step_bc_three_cancel_down() -> void:
	_step_bc_three_down()


func _step_bc_three_cancel_move() -> void:
	for i in 3:
		_drag(i, _vp_to_window(_three[i] + Vector2(0, -60)), Vector2(0, -60))


func _step_bc_three_cancel_fourth() -> void:
	_check(not battle.overlay.ghosts.is_empty(), "ghost before the cancel")
	_touch(3, _vp_to_window(_three[0] + Vector2(0, 120)), true)


func _step_bc_three_cancel_up() -> void:
	_check(battle.overlay.ghosts.is_empty(), "a fourth finger cancels the group move")
	for i in 4:
		_touch(i, _vp_to_window(_three[mini(i, 2)]), false)


func _step_bc_check_three_cancel() -> void:
	_check(_pending_moves() == _bc_pending0, "the cancelled move issues no orders")


func _step_bc_alt_down() -> void:
	_no_double_tap()
	var c := get_root().get_visible_rect().size * 0.5
	_three[0] = c
	_mouse(c, true, {"alt": true})


func _step_bc_alt_drag() -> void:
	for k in range(1, 6):
		_mouse_move(_three[0] + Vector2(12 * k, 0), Vector2(12, 0), {"alt": true})


func _step_bc_alt_wheel() -> void:
	_mouse(_three[0] + Vector2(60, 0), true, {}, MOUSE_BUTTON_WHEEL_DOWN)
	_key(KEY_E)


func _step_bc_check_alt_ghost() -> void:
	_check(not battle.overlay.ghosts.is_empty() and battle.overlay.ghost_hint.contains("+30"),
		"Alt+drag shows the ghost; wheel and E turn it 15 degrees each (%s)" % battle.overlay.ghost_hint)


func _step_bc_alt_up() -> void:
	_mouse(_three[0] + Vector2(60, 0), false, {"alt": true})


func _step_bc_check_alt_orders() -> void:
	var n := _pending_moves() - _bc_pending0
	_check(n == battle.selection.size(), "releasing the Alt+drag issues the moves (%d)" % n)
	battle._select(-1)


func _step_bc_box_down() -> void:
	_no_double_tap()
	# A box around the first two infantry units, starting on empty ground.
	var a := _unit_screen(_bc[0])
	var b := _unit_screen(_bc[1])
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(10, 60)
	_three[0] = lo
	_three[1] = Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(10, 10)
	_mouse(_root_from_window(lo), true)


func _root_from_window(p: Vector2) -> Vector2:
	return root.get_final_transform().affine_inverse() * p


func _step_bc_box_drag() -> void:
	var a := _root_from_window(_three[0])
	var b := _root_from_window(_three[1])
	for k in range(1, 6):
		_mouse_move(a.lerp(b, k / 5.0), (b - a) / 5.0)


## The box as it is drawn mid-drag: the screen's rectangle from the press to the pointer (2026-11-06).
func _step_bc_check_box_drawn() -> void:
	var ov = battle.overlay
	_check(ov.box_on and ov.box_sa.distance_to(_root_from_window(_three[0])) < 1.0 \
		and ov.box_sb.distance_to(_root_from_window(_three[1])) < 1.0,
		"3D view: the drag box is drawn from the screen points pressed and dragged to (%s - %s)" % [str(ov.box_sa), str(ov.box_sb)])


func _step_bc_box_up() -> void:
	_mouse(_root_from_window(_three[1]), false)


func _step_bc_check_box() -> void:
	_check(battle.selection.has(_bc[0]) and battle.selection.has(_bc[1]), "a mouse drag box selects the units inside (%s)" % str(battle.selection))


# ---- Rome mouse scheme ----

var _rm_spot := Vector2.ZERO   # viewport position of empty ground
var _rm_seq := 0
var _rm_off := 0.0
var _rm_order: Array[int] = []


func _rm_mouse_move_r(pos: Vector2, rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = _vp_to_window(pos)
	e.global_position = e.position
	e.relative = rel
	e.button_mask = MOUSE_BUTTON_MASK_RIGHT
	Input.parse_input_event(e)


## A viewport point near the middle with no unit marker or footprint under it.
func _rm_empty_spot(from_x: float) -> Vector2:
	var vs := get_root().get_visible_rect().size
	for yy in range(2, 9):
		for xx in range(2, 9):
			var p := Vector2(vs.x * (from_x + xx * 0.05), vs.y * yy * 0.1)
			var w := battle._screen_to_world(p)
			# (inside the field with room for a group's spread: a turned 3D view puts the same screen point near an edge)
			var fw := battle.sim.field_w / 1024.0 * Battle.PX_PER_M
			var fh := battle.sim.field_h / 1024.0 * Battle.PX_PER_M
			var edge := 80.0 * Battle.PX_PER_M
			if w.x < edge or w.y < edge or w.x > fw - edge or w.y > fh - edge:
				continue
			if battle._pick_unit(w) < 0 and battle._pick_unit(w + Vector2(60, 0)) < 0 \
					and battle._pick_unit(w - Vector2(60, 0)) < 0 and not battle.hud.is_over_ui(p):
				return p
	return vs * 0.5


func _rm_orders_since(seq_n: int, typ: int) -> Array:
	var out: Array = []
	for o in battle.sim.pending_orders:
		if int(o["type"]) == typ:
			out.append(o)
	return out.slice(maxi(0, out.size() - seq_n))


func _step_rm_ground_deselect() -> void:
	_no_double_tap()
	battle._select(_bc[0])
	_rm_spot = _rm_empty_spot(0.0)
	_mouse(_rm_spot, true)
	_mouse(_rm_spot, false)


func _step_rm_check_deselect() -> void:
	_check(battle.selection.is_empty(), "mouse: left click on empty ground deselects (%s)" % str(battle.selection))


func _step_rm_select_replace() -> void:
	_no_double_tap()
	battle._select(_bc[1])
	_seq_pm = _pending_moves()
	var p := _marker_screen(_bc[0])
	_mouse(p, true)
	_mouse(p, false)


var _seq_pm := 0


func _step_rm_check_replace() -> void:
	_check(battle.selection == [_bc[0]], "mouse: left click on a unit replaces the selection (%s)" % str(battle.selection))
	_check(_pending_moves() == _seq_pm, "mouse: left click on a friendly unit issues no move")


func _step_rm_box_down() -> void:
	_no_double_tap()
	battle._select(_bc[2])
	var a := _unit_screen(_bc[0])
	var b := _unit_screen(_bc[1])
	_three[0] = Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(10, 60)
	_three[1] = Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(10, 10)
	_mouse(_root_from_window(_three[0]), true)


func _step_rm_box_drag() -> void:
	var a := _root_from_window(_three[0])
	var b := _root_from_window(_three[1])
	for k in range(1, 6):
		_mouse_move(a.lerp(b, k / 5.0), (b - a) / 5.0)


func _step_rm_box_up() -> void:
	_mouse(_root_from_window(_three[1]), false)


func _step_rm_check_box() -> void:
	_check(battle.selection.has(_bc[0]) and battle.selection.has(_bc[1]) and not battle.selection.has(_bc[2]),
		"mouse: left drag with a selection draws a box that replaces it (%s)" % str(battle.selection))
	_check(_pending_moves() == _seq_pm, "mouse: the box issues no order")
	battle._select(-1)
	battle._select(_bc[0])
	battle._toggle_in_selection(_bc[1])


func _step_rm_right_move() -> void:
	_rm_seq = _pending_moves()
	# (the group move keeps the units' anchors, where their orders end, relative to each other: not their centres, which
	# are still walking at some yaws)
	_rm_off = Vector2(battle.orders.value(_bc[1], "ax") - battle.orders.value(_bc[0], "ax"),
		battle.orders.value(_bc[1], "ay") - battle.orders.value(_bc[0], "ay")).length()
	_rm_spot = _rm_empty_spot(0.0)
	_no_double_tap()
	battle._last_rtap_time = -10.0
	_mouse(_rm_spot, true, {}, MOUSE_BUTTON_RIGHT)
	_mouse(_rm_spot, false, {}, MOUSE_BUTTON_RIGHT)


func _step_rm_check_move() -> void:
	var os := _rm_orders_since(2, BattleSim.ORDER_MOVE)
	_check(_pending_moves() - _rm_seq == 2 and os.size() == 2, "mouse: right click on the ground moves both selected units (%d)" % (_pending_moves() - _rm_seq))
	if os.size() == 2:
		var d := Vector2(os[0]["x"] - os[1]["x"], os[0]["y"] - os[1]["y"]).length()
		_check(absf(d - _rm_off) < 2.0 * 1024.0, "mouse: the group keeps its relative positions (%.1f m apart, was %.1f)" % [d / 1024.0, _rm_off / 1024.0])
		var c := Vector2(os[0]["x"] + os[1]["x"], os[0]["y"] + os[1]["y"]) * 0.5 / 1024.0 * Battle.PX_PER_M
		var want: Vector2 = battle._screen_to_world(_rm_spot)
		_check(c.distance_to(want) < 15.0, "mouse: the group's centre goes to the clicked point (%.1f px off)" % c.distance_to(want))
	_check(battle.selection.size() == 2, "mouse: the selection stays after the order")


func _step_rm_right_attack() -> void:
	_rm_seq = _rm_orders_since(100, BattleSim.ORDER_ATTACK).size()
	var e := -1
	for u in battle.sim.n_units:
		if battle.sim.u_side[u] != 0 and battle.sim.u_state[u] == BattleSim.U_READY:
			e = u
			break
	_rm_off = e
	_focus(battle.sim.u_cx[e], battle.sim.u_cy[e])
	_no_double_tap()
	battle._last_rtap_time = -10.0
	var p := _marker_screen(e)
	_mouse(p, true, {}, MOUSE_BUTTON_RIGHT)
	_mouse(p, false, {}, MOUSE_BUTTON_RIGHT)


func _step_rm_check_attack() -> void:
	var n := _rm_orders_since(100, BattleSim.ORDER_ATTACK).size()
	_check(n - _rm_seq == 2, "mouse: right click on an enemy orders both selected units to attack (%d)" % (n - _rm_seq))
	_focus(battle.sim.u_cx[_bc[0]], battle.sim.u_cy[_bc[0]])
	battle._select(_bc[2])
	battle._toggle_in_selection(_bc[0])
	battle._toggle_in_selection(_bc[1])


func _step_rm_right_drag() -> void:
	_rm_seq = _pending_moves()
	_rm_order.clear()
	for u in battle.selection:
		_rm_order.append(u)
	var a := get_root().get_visible_rect().size * Vector2(0.3, 0.6)
	var b := a + Vector2(150, 0)
	_rm_spot = b - a
	_mouse(a, true, {}, MOUSE_BUTTON_RIGHT)
	for k in range(1, 6):
		_rm_mouse_move_r(a.lerp(b, k / 5.0), (b - a) / 5.0)
	_check(battle.overlay.preview_on and battle.overlay.preview_group().size() == 3, "mouse: right drag shows the line preview with a slot per unit")
	_mouse(b, false, {}, MOUSE_BUTTON_RIGHT)


func _step_rm_check_drag() -> void:
	var os := _rm_orders_since(3, BattleSim.ORDER_MOVE)
	_check(_pending_moves() - _rm_seq == 3 and os.size() == 3 and not battle.overlay.preview_on, "mouse: right drag lays out a line, one move per unit (%d)" % (_pending_moves() - _rm_seq))
	if os.size() == 3:
		# Left to right along the drag (+x on screen) in the units' current order.
		var before: Array = _rm_order.duplicate()
		# (screen-right in world terms: BoardView.dir_world, not world east, which a turned 3D view does not share)
		var right := BoardView.dir_world(Vector2(1, 0)).normalized()
		before.sort_custom(func(x: int, y: int) -> bool: return Vector2(battle.sim.u_cx[x], battle.sim.u_cy[x]).dot(right) < Vector2(battle.sim.u_cx[y], battle.sim.u_cy[y]).dot(right))
		var after: Array = os.duplicate()
		after.sort_custom(func(x, y) -> bool: return Vector2(x["x"], x["y"]).dot(right) < Vector2(y["x"], y["y"]).dot(right))
		var same := true
		for i in 3:
			same = same and int(after[i]["unit"]) == int(before[i])
		_check(same, "mouse: the units keep their left-to-right order along the line")
		var dline := Vector2(os[0]["x"] - os[1]["x"], os[0]["y"] - os[1]["y"])
		_check(absf(dline.cross(right)) < 1024.0, "mouse: the line is straight along the drag (%.2f m off)" % (absf(dline.cross(right)) / 1024.0))
	battle._select(-1)


# ---- card strip: drag to reorder ----

var _ro0: Array[int] = []
var _ro_hash := 0
var _ro_seq := 0
var _ro_t0 := 0
var _ro_p := Vector2.ZERO
var _ro_sel: Array = []


func _ro_card(i: int) -> Rect2:
	return (battle.hud._cards[battle.hud.display_order()[i]] as Control).get_global_rect()


func _ro_box_order() -> Array:
	var out: Array = []
	for c in battle.hud.cards_box.get_children():
		out.append(battle.hud._cards.find_key(c))
	return out


func _step_ro_start() -> void:
	if not battle.paused:
		battle._toggle_pause()
	battle._select(-1)
	_no_double_tap()
	_ro0 = battle.hud.display_order()
	_ro_hash = battle.sim.state_hash()
	_ro_seq = battle.sim._order_seq
	_check(_ro0.size() >= 4, "enough cards to reorder (%d)" % _ro0.size())
	# Desktop: press on the first card and drag it past the third.
	var a := _ro_card(0).get_center()
	var r := _ro_card(2)
	_ro_p = r.get_center() + Vector2(r.size.x * 0.3, 0)
	_mouse(a, true)
	for k in range(1, 6):
		_mouse_move(a.lerp(_ro_p, k / 5.0), (_ro_p - a) / 5.0)


func _step_ro_mouse_up() -> void:
	_check(battle.hud._reorder.is_active(), "a mouse drag lifts the card")
	_mouse(_ro_p, false)


func _step_ro_check_mouse() -> void:
	var want: Array = [_ro0[1], _ro0[2], _ro0[0]]
	want.append_array(_ro0.slice(3))
	_check(battle.hud.display_order() == want, "a mouse drag moves the card after the third (%s -> %s)" % [str(_ro0), str(battle.hud.display_order())])
	_check(_ro_box_order() == want, "the strip shows the new order")
	_check(battle.selection.is_empty() and not battle.hud.book.visible, "the drag selects nothing and opens no page")
	_check(battle.sim.state_hash() == _ro_hash and battle.sim._order_seq == _ro_seq, "view only: no order, the sim state unchanged")
	_check(int(battle._input_counts.get("card_reorder", 0)) == 1, "counted for telemetry")


func _step_ro_click() -> void:
	_no_double_tap()
	var p := _ro_card(2).get_center()
	_mouse(p, true)
	_mouse(p, false)


func _step_ro_check_click() -> void:
	_check(battle.selection == [_ro0[0]], "a click on the moved card still selects its unit (%s)" % str(battle.selection))
	_tap_control(battle.hud.group_buttons["all"])


func _step_ro_group() -> void:
	var want: Array = []
	for u in battle.hud.display_order():
		if battle.sim.u_state[u] == BattleSim.U_READY:
			want.append(u)
	_check(battle.selection == want, "All selects in the strip's order (%s)" % str(battle.selection))
	_ro_sel = battle.selection.duplicate()
	_ro0 = battle.hud.display_order()


## Touch: a long press on the fourth card lifts it, a drag takes it first.
func _step_ro_touch_down() -> void:
	_no_double_tap()
	_ro_p = _vp_to_window(_ro_card(3).get_center())
	_ro_t0 = Time.get_ticks_msec()
	_touch(0, _ro_p, true)


func _step_ro_touch_wait() -> void:
	if Time.get_ticks_msec() - _ro_t0 < 500:
		steps.push_front(_step_ro_touch_wait)


func _step_ro_touch_drag() -> void:
	_check(battle.hud._reorder.is_active(), "a touch long press lifts the card")
	var r := _ro_card(0)
	var to := _vp_to_window(r.get_center() - Vector2(r.size.x * 0.3, 0))
	var prev := _ro_p
	for k in range(1, 7):
		var p := _ro_p.lerp(to, k / 6.0)
		_drag(0, p, p - prev)
		prev = p
	_ro_p = to


func _step_ro_touch_up() -> void:
	_touch(0, _ro_p, false)


func _step_ro_check_touch() -> void:
	var want: Array = [_ro0[3], _ro0[0], _ro0[1], _ro0[2]]
	want.append_array(_ro0.slice(4))
	_check(battle.hud.display_order() == want, "long press and drag moves the card first (%s)" % str(battle.hud.display_order()))
	_check(not battle.hud.book.visible and battle.selection == _ro_sel, "the touch drag opens no page and keeps the selection (%s, book %s)" % [str(battle.selection), str(battle.hud.book.visible)])
	_check(not battle.hud._reorder.is_active() and not Hud.TouchScroll.hold, "the lift is over")
	_ro0 = battle.hud.display_order()


## A quick touch drag (no long press) moves nothing.
func _step_ro_short_drag() -> void:
	_no_double_tap()
	var a := _vp_to_window(_ro_card(1).get_center())
	var b := _vp_to_window(_ro_card(3).get_center())
	_touch(0, a, true)
	var prev := a
	for k in range(1, 5):
		var p := a.lerp(b, k / 4.0)
		_drag(0, p, p - prev)
		prev = p
	_touch(0, b, false)


func _step_ro_check_short() -> void:
	_check(battle.hud.display_order() == _ro0, "a quick touch drag moves no card")
	_check(battle.selection == _ro_sel and not battle.hud.book.visible, "nor selects or opens anything (%s)" % str(battle.selection))


func _step_ro_pages() -> void:
	battle._open_book(-1, "book_open")
	battle.hud.book.close()
	battle._open_controls()
	battle.hud.controls.close()


func _step_ro_check_pages() -> void:
	_check(battle.hud.display_order() == _ro0 and _ro_box_order() == _ro0, "the order survives the unit book and the controls page")


# ---- gate doorway taps ----

var _gd_gate := -1
var _gd_sel := -1     # a selected defender unit (not on the wall)
var _gd_wall := -1    # a defender unit on the wall whose marker overlaps the doorway
var _gd_on := -1      # the toggle a tap should ask for (1 close, 0 open)
var _gd_moves0 := 0


## World point (px) at gate g's frame position (fx along the wall, fy
## outward; sim units).
func _gd_point(g: int, fx: float, fy: float) -> Vector2:
	var sim := battle.sim
	var a: float = sim.g_dir[g] * TAU / 1024.0
	var p := Vector2(sim.g_x[g], sim.g_y[g]) + Vector2(-sin(a), cos(a)) * fx + Vector2(cos(a), sin(a)) * fy
	return p / 1024.0 * Battle.PX_PER_M


func _gd_gate_orders() -> Array:
	var out: Array = []
	for o in battle.sim.pending_orders:
		if int(o["type"]) == BattleSim.ORDER_GATE:
			out.append(o)
	return out


func _gd_tap(w: Vector2) -> void:
	_no_double_tap()
	var p := _world_to_screen(w)
	_touch(0, p, true)
	_touch(0, p, false)


## Walled city (walls 2, inner ring) defended by the player (side 0).
func _step_gd_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.custom_scenario = Scenarios.siege_test(303, 2, 2, MapGen.PAL_ARID, Terrain.K_FLAT, 0)
	battle.seed_value = 7
	root.add_child(battle)


func _step_gd_tap_door() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	_check(sim.city_def == battle.player_side and sim.n_gates > 0,
		"gate test: the player defends a walled city (%d gates)" % sim.n_gates)
	# The last gate that is not broken (inner ring gates come after the outer ones).
	for g in sim.n_gates:
		if sim.g_state[g] != BattleSim.GATE_BROKEN:
			_gd_gate = g
	_gd_on = 1 if sim.g_state[_gd_gate] == BattleSim.GATE_OPEN else 0
	for u in sim.n_units:
		if sim.u_side[u] != 0 or sim.u_state[u] != BattleSim.U_READY:
			continue
		if sim.u_wall[u] > 0 and _gd_wall < 0:
			_gd_wall = u
		elif sim.u_wall[u] == 0 and _gd_sel < 0:
			_gd_sel = u
	_check(_gd_gate >= 0 and _gd_wall >= 0 and _gd_sel >= 0,
		"gate test: a gate, a wall unit and a ground unit (%d %d %d)" % [_gd_gate, _gd_wall, _gd_sel])
	battle.camera.zoom = Vector2(1, 1)
	_focus(sim.g_x[_gd_gate], sim.g_y[_gd_gate])
	battle._select(_gd_sel)
	_gd_moves0 = _pending_moves()
	_gd_tap(_gd_point(_gd_gate, 0, 0))


func _step_gd_check_door() -> void:
	var go := _gd_gate_orders()
	_check(go.size() == 1 and int(go[0]["gate"]) == _gd_gate and int(go[0]["on"]) == _gd_on,
		"defender with a unit selected: a tap on the gate's doorway toggles it (%s)" % str(go))
	_check(battle.selection == [_gd_sel], "the selection is kept (%s)" % str(battle.selection))
	_check(_pending_moves() == _gd_moves0, "no move is queued by the gate tap")


## Put the wall unit's marker over the doorway's edge along the wall, then
## tap the doorway inside that marker's hit circle.
func _step_gd_tap_door_marker() -> void:
	var sim := battle.sim
	var touch_r: int = battle._marker_hit_r()
	var rx := maxi((sim.g_hw[_gd_gate] + 1) * 1024, touch_r)
	var mr := maxf(Overlay.MARKER_MIN_R, Overlay.MARKER_SCREEN_R / battle.camera.zoom.x)
	# The unit's centre under its marker (the marker floats marker_dy above it on the board, and a wall walk's height more:
	# the oblique view).
	var mkb := BoardView.to_board(_gd_point(_gd_gate, rx + 512, 0)) + Vector2(0, Overlay.marker_dy(mr) + TrayLayer.wall_lift(sim, _gd_wall))
	var cw := BoardView.to_world(mkb) / Battle.PX_PER_M * 1024.0
	var cx := int(round(cw.x))
	var cy := int(round(cw.y))
	# Test set-up only (paused, view picking): the unit stands on the wall
	# next to the gate, its marker floating over the doorway.
	var dx: int = cx - sim.u_cx[_gd_wall]
	var dy: int = cy - sim.u_cy[_gd_wall]
	sim.u_cx[_gd_wall] = cx
	sim.u_cy[_gd_wall] = cy
	sim.u_minx[_gd_wall] += dx
	sim.u_maxx[_gd_wall] += dx
	sim.u_miny[_gd_wall] += dy
	sim.u_maxy[_gd_wall] += dy
	var tap := _gd_point(_gd_gate, rx - 512, 0)
	_check(battle._pick_unit(tap) == _gd_wall, "the wall unit's marker covers the doorway tap point")
	_gd_tap(tap)


func _step_gd_check_door_marker() -> void:
	var go := _gd_gate_orders()
	_check(go.size() == 2 and int(go[1]["gate"]) == _gd_gate,
		"a doorway tap under a wall unit's marker toggles the gate (%d gate orders)" % go.size())
	_check(battle.selection == [_gd_sel], "... and does not select the unit on the wall (%s)" % str(battle.selection))
	_check(_pending_moves() == _gd_moves0, "... nor move anything")


func _step_gd_tap_marker() -> void:
	var sim := battle.sim
	var rx := maxi((sim.g_hw[_gd_gate] + 1) * 1024, battle._marker_hit_r())
	var tap := _gd_point(_gd_gate, rx + 512, 0)
	_check(battle._gate_doorway(tap) < 0, "the marker's centre is outside the doorway")
	# A plain tap with a selection is a move; selecting needs a long press.
	battle._tap(battle.world_to_screen(tap), false, true)


func _step_gd_check_marker() -> void:
	_check(battle.selection == [_gd_wall], "a long press on the marker just outside the doorway selects the unit (%s)" % str(battle.selection))
	_check(_gd_gate_orders().size() == 2, "... and asks nothing of the gate")


## Touch has no hover: a tap with a unit selected in a city battle leaves the
## overlay's hover point unset (no route preview to the last tap); a mouse
## (the touch flag off) still sets it.
func _hv_pt() -> Vector2:
	return battle.world_to_screen(_gd_point(_gd_gate, 6 * 1024, -8 * 1024))


func _step_hover_touch() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	battle._select(_gd_sel)
	battle.overlay.hover_w = Vector2(-1, -1)
	var was: int = battle.UiScale._touch_override
	battle.UiScale._touch_override = 1
	var p := _world_to_screen(_gd_point(_gd_gate, 6 * 1024, -8 * 1024))
	_no_double_tap()
	_mouse_move(_hv_pt(), Vector2(3, 3))   # the emulated motion a touch brings
	_touch(0, p, true)
	_touch(0, p, false)
	battle.UiScale._touch_override = was
	_check(sim.city_on != 0, "hover: a city battle")


func _step_hover_mouse() -> void:
	_check(battle.overlay.hover_w.x < 0.0, "hover: after a touch press and release the hover point is unset (%s)" % str(battle.overlay.hover_w))
	battle._select(_gd_sel)
	var was: int = battle.UiScale._touch_override
	battle.UiScale._touch_override = 1
	_mouse_move(_hv_pt(), Vector2(3, 3))
	battle.UiScale._touch_override = was
	_check(battle.overlay.hover_w.x < 0.0, "hover: touch-flag motion does not set it")


func _step_hover_mouse2() -> void:
	battle._select(_gd_sel)
	var was: int = battle.UiScale._touch_override
	battle.UiScale._touch_override = 0
	_mouse_move(_hv_pt(), Vector2(3, 3))
	battle.UiScale._touch_override = was
	_check(battle.overlay.hover_w.x >= 0.0, "hover: a mouse (touch flag off) sets it for the preview")


# Click / tap on a wall stretch mans THAT stretch (not the nearest); a click in
# a doorway stays the gate's; a tap on the street brings men down.
var _wc_near := -1
var _wc_far := -1
var _wc_pt := Vector2.ZERO     # world px, the middle of the far stretch's walkway
var _wc_moves0 := 0


func _wc_moves_of(u: int) -> Array:
	var out: Array = []
	for o in battle.sim.pending_orders:
		if int(o["type"]) == BattleSim.ORDER_MOVE and int(o["unit"]) == u:
			out.append(o)
	return out


func _step_wc_click() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	_check(not battle.hud.has_method("set_wall_buttons") and battle.hud.get("man_wall_button") == null,
		"the Man the wall / Come down buttons are gone from the HUD")
	_wc_near = BattleSim.man_wall_target(sim, _gd_sel).z
	_check(_wc_near >= 0, "wall click: the ground unit has a nearest stretch (%d)" % _wc_near)
	_wc_far = -1
	var best := 0
	for sg in sim.ws_x0.size():
		if sg == _wc_near:
			continue
		var m := BattleSim.seg_pt(sim, sg, BattleSim.seg_len(sim, sg) / 2)
		var w := Vector2(m.x, m.y) / 1024.0 * Battle.PX_PER_M
		if BattleSim.wall_stretch_at(sim, m.x, m.y) != sg or battle._gate_doorway(w) >= 0 or battle._pick_unit(w) >= 0:
			continue
		var d: int = absi(m.x - sim.u_ax[_gd_sel]) + absi(m.y - sim.u_ay[_gd_sel])
		if _wc_far < 0 or d < best:   # (the nearest of the others: a fair rival)
			_wc_far = sg
			best = d
			_wc_pt = w
	_check(_wc_far >= 0, "wall click: another clickable stretch (%d, near %d)" % [_wc_far, _wc_near])
	battle.camera.zoom = Vector2(1, 1)
	_focus(int(_wc_pt.x / Battle.PX_PER_M * 1024.0), int(_wc_pt.y / Battle.PX_PER_M * 1024.0))
	battle._select(_gd_sel)
	var was: int = battle.UiScale._touch_override
	battle.UiScale._touch_override = 0
	_no_double_tap()
	var p: Vector2 = battle.world_to_screen(_wc_pt)
	_mouse(p, true)
	_mouse(p, false)
	battle.UiScale._touch_override = was


func _wc_check_order(what: String) -> void:
	var sim := battle.sim
	var mv := _wc_moves_of(_gd_sel)
	_check(mv.size() == 1, "%s: one move for the selected unit (%d)" % [what, mv.size()])
	if mv.size() == 1:
		var mo: Dictionary = mv[0]
		_check(BattleSim.wall_stretch_at(sim, int(mo["x"]), int(mo["y"])) == _wc_far,
			"%s: the order lands on the clicked stretch %d, not the nearest %d" % [what, _wc_far, _wc_near])
		_check(int(mo["facing"]) == sim.ws_dir[_wc_far], "%s: facing the stretch's way" % what)
	_check(battle.overlay._stretch_flash == _wc_far, "%s: the stretch lights up" % what)
	_check(battle.selection == [_gd_sel], "%s: the selection is kept" % what)


func _step_wc_check_click() -> void:
	_wc_check_order("click on a stretch")
	battle.sim.pending_orders.clear()
	battle.overlay._stretch_flash = -1


func _step_wc_tap() -> void:
	battle._select(_gd_sel)
	var was: int = battle.UiScale._touch_override
	battle.UiScale._touch_override = 1
	_no_double_tap()
	var p := _world_to_screen(_wc_pt)
	_touch(0, p, true)
	_touch(0, p, false)
	battle.UiScale._touch_override = was


func _step_wc_check_tap() -> void:
	_wc_check_order("tap on a stretch")
	battle.sim.pending_orders.clear()
	battle.overlay._stretch_flash = -1


func _step_wc_door() -> void:
	battle._select(_gd_sel)
	_wc_moves0 = _pending_moves()
	var gos0 := _gd_gate_orders().size()
	_focus(battle.sim.g_x[_gd_gate], battle.sim.g_y[_gd_gate])
	var was: int = battle.UiScale._touch_override
	battle.UiScale._touch_override = 0
	_no_double_tap()
	var p: Vector2 = battle.world_to_screen(_gd_point(_gd_gate, 0, 0))
	_mouse(p, true)
	_mouse(p, false)
	battle.UiScale._touch_override = was
	_wc_near = gos0   # (reused: the gate orders before the click)


func _step_wc_check_door() -> void:
	_check(_gd_gate_orders().size() == _wc_near + 1, "a click in the doorway is about the gate (%d gate orders)" % _gd_gate_orders().size())
	_check(_pending_moves() == _wc_moves0, "... and mans no wall")
	battle.sim.pending_orders.clear()


## A tap on the street from the wall top: a plain move, accepted, and the men
## come down a stair (the sim runs on to check it).
func _step_wc_down() -> void:
	var sim := battle.sim
	battle._select(_gd_wall)
	_check(sim.u_wall[_gd_wall] > 0, "coming down: the unit stands on a wall")
	var sg: int = sim.u_wall[_gd_wall] - 1
	var inside: Vector2i = sim.wall_inside(sg, sim.u_cx[_gd_wall], sim.u_cy[_gd_wall])
	var w := Vector2(inside.x, inside.y) / 1024.0 * Battle.PX_PER_M
	_check(BattleSim.wall_stretch_at(sim, inside.x, inside.y) < 0, "coming down: the street point is not wall")
	_focus(inside.x, inside.y)
	var was: int = battle.UiScale._touch_override
	battle.UiScale._touch_override = 1
	_no_double_tap()
	var p := _world_to_screen(w)
	_touch(0, p, true)
	_touch(0, p, false)
	battle.UiScale._touch_override = was


func _step_wc_check_down() -> void:
	var sim := battle.sim
	var mv := _wc_moves_of(_gd_wall)
	_check(mv.size() == 1 and BattleSim.wall_stretch_at(sim, int(mv[0]["x"]), int(mv[0]["y"])) < 0,
		"a tap on the street from the wall: one ordinary move (%d)" % mv.size())
	var gx: int = int(mv[0]["x"])
	var gy: int = int(mv[0]["y"])
	var n := 0
	var d2 := 0
	while n < 4000:
		sim.step()
		n += 1
		var ex: int = sim.u_cx[_gd_wall] - gx
		var ey: int = sim.u_cy[_gd_wall] - gy
		d2 = ex * ex + ey * ey
		if sim.u_wall[_gd_wall] == 0 and sim.u_stair[_gd_wall] == 0 and d2 < 6 * 6 * 1024 * 1024:
			break
	_check(sim.u_wall[_gd_wall] == 0 and d2 < 6 * 6 * 1024 * 1024,
		"... and the men are down in the street within 6 m of it after %d ticks (%d m off)" % [n, int(sqrt(d2) / 1024.0)])


# Siege equipment (part 2b): tap a piece to pick it up, refusals, tap a
# stretch with a carried set to plant it, the Drop button.
var _eq_inf := -1
var _eq_cav := -1
var _eq_lp := Vector2i(-1, -1)


func _eq_orders(typ: int) -> Array:
	var out: Array = []
	for o in battle.sim.pending_orders:
		if int(o["type"]) == typ:
			out.append(o)
	return out


func _step_eq_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.custom_scenario = Scenarios.siege_test(303, 2, 2, MapGen.PAL_ARID, Terrain.K_FLAT, 1, -1, MapGen.PLAN_RING,
		0, {"ladders": 2, "ram": 1})
	battle.seed_value = 7
	root.add_child(battle)


## Cavalry and foot selected, a tap on ladder set 0: the foot goes for it.
func _step_eq_tap_piece() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	_check(sim.n_eq == 3, "equipment: two ladder sets and a ram on the ground (%d)" % sim.n_eq)
	for u in sim.n_units:
		if sim.u_side[u] != 0:
			continue
		if sim.u_cls[u] == UT.CLS_INF and _eq_inf < 0:
			_eq_inf = u
		elif sim.u_cls[u] == UT.CLS_CAV and _eq_cav < 0:
			_eq_cav = u
	battle.camera.zoom = Vector2(1, 1)
	_focus(sim.q_x[0], sim.q_y[0])
	battle._select(_eq_cav)
	_gd_tap(Vector2(sim.q_x[0], sim.q_y[0]) / 1024.0 * Battle.PX_PER_M)
	_check(_eq_orders(BattleSim.ORDER_PICKUP).is_empty(), "cavalry alone: a tap on the ladders picks nothing up")
	battle._toggle_in_selection(_eq_inf)
	_gd_tap(Vector2(sim.q_x[0], sim.q_y[0]) / 1024.0 * Battle.PX_PER_M)


func _step_eq_check_piece() -> void:
	var po := _eq_orders(BattleSim.ORDER_PICKUP)
	_check(po.size() == 1 and int(po[0]["unit"]) == _eq_inf and int(po[0]["equip"]) == 0,
		"cavalry and foot selected, a tap on the ladders: the foot picks them up (%s)" % str(po))
	_check(battle.orders.value(_eq_inf, "pick") == 0, "the preview knows the pick-up")
	# Carrying the set from here on (test set-up: picked up at once); the
	# camera goes to a stretch it can be planted on (the tap comes next frame).
	var sim := battle.sim
	sim.pending_orders.clear()
	battle.orders.refresh()
	sim.u_carry[_eq_inf] = 0
	sim.q_state[0] = BattleSim.Q_CARRIED
	sim.q_unit[0] = _eq_inf
	battle._select(_eq_inf)
	for sg in sim.ws_x0.size():
		var mp: Vector2i = BattleSim.seg_pt(sim, sg, BattleSim.seg_len(sim, sg) / 2)
		if BattleSim.ladder_set_for(sim, _eq_inf, sg, mp.x, mp.y) == 0:
			_eq_lp = mp
			break
	_check(_eq_lp.x >= 0, "a stretch the carried set can be planted on")
	_focus(_eq_lp.x, _eq_lp.y)


## Carrying the set, a tap on the stretch; an enemy tapped while carrying
## is refused.
func _step_eq_tap_wall() -> void:
	var sim := battle.sim
	# (The wall tap's own path - _tap, wall_refusal, the move order - is
	# given exactly; the camera may not sit where the walkway is.)
	_check(battle.orders.wall_refusal(_eq_inf, _eq_lp.x, _eq_lp.y) == "", "no refusal for planting there")
	battle._queue(BattleSim.make_move_order(0, _eq_inf, _eq_lp.x, _eq_lp.y, 768, 20 * 1024, 0))
	sim.u_carry[_eq_cav] = -1
	_check(battle.orders.wall_refusal(_eq_cav, _eq_lp.x, _eq_lp.y).contains("Only foot"),
		"cavalry ordered onto the wall: refused (%s)" % battle.orders.wall_refusal(_eq_cav, _eq_lp.x, _eq_lp.y))


func _step_eq_check_wall() -> void:
	var mo := _eq_orders(BattleSim.ORDER_MOVE)
	_check(mo.size() == 1 and int(mo[0]["unit"]) == _eq_inf, "carrying ladders, a tap on the wall: a move there (%s)" % str(mo))
	var wp: Dictionary = battle.orders.wall_plan(_eq_inf)
	_check(str(wp.get("mode", "")) == "ladder" and bool(wp.get("plant", false)),
		"the preview: PLANT LADDERS HERE (%s %s)" % [str(wp.get("mode", "")), str(wp.get("plant", false))])
	var enemy := -1
	for u in battle.sim.n_units:
		if battle.sim.u_side[u] == 1 and not battle.sim.is_tower(u):
			enemy = u
			break
	battle._queue(BattleSim.make_attack_order(0, _eq_inf, enemy, 0))
	_check(battle.orders.value(_eq_inf, "order") == BattleSim.O_MOVE and battle.orders.value(_eq_inf, "target") < 0,
		"carrying: an attack order is refused by the rule (the plant move stands)")
	battle._refresh_actions()
	_check(battle.hud.drop_button.visible, "the Drop button shows while a selected unit carries")


func _step_eq_drop() -> void:
	battle.sim.pending_orders.clear()
	battle.orders.refresh()
	battle.hud.drop_button.pressed.emit()


func _step_eq_check_drop() -> void:
	var dr := _eq_orders(BattleSim.ORDER_DROP)
	_check(dr.size() == 1 and int(dr[0]["unit"]) == _eq_inf, "Drop: the carrier puts the ladders down (%s)" % str(dr))


## The set planted on the stretch (test set-up), the carrier free again: a
## tap on the planted ladders' foot (the ground below the wall, where the
## set is drawn) sends the selected foot up them (2026-11-01: the owner's
## "single use?" report; before, a plain move to the foot).
func _step_eq_plant() -> void:
	var sim := battle.sim
	sim.pending_orders.clear()
	battle.orders.refresh()
	var wl := BattleSim.wall_snap(sim, _eq_lp.x, _eq_lp.y)
	var lf := BattleSim.ladder_foot(sim, wl.z, wl.x, wl.y)
	sim.u_carry[_eq_inf] = -1
	sim.q_unit[0] = -1
	sim.q_state[0] = BattleSim.Q_PLANTED
	sim.q_seg[0] = wl.z
	sim.q_x[0] = lf.x
	sim.q_y[0] = lf.y
	sim.q_wx[0] = wl.x
	sim.q_wy[0] = wl.y
	battle._select(_eq_inf)
	_focus(lf.x, lf.y)


func _step_eq_tap_planted() -> void:
	var sim := battle.sim
	_check(BattleSim.wall_snap(sim, sim.q_x[0], sim.q_y[0]).z < 0, "the planted set's foot is off the wall")
	_check(battle._planted_at(Vector2(sim.q_x[0], sim.q_y[0]) / 1024.0 * Battle.PX_PER_M) == 0, "the tap finds the planted set")
	_gd_tap(Vector2(sim.q_x[0], sim.q_y[0]) / 1024.0 * Battle.PX_PER_M)


func _step_eq_check_planted() -> void:
	var sim := battle.sim
	var mo := _eq_orders(BattleSim.ORDER_MOVE)
	var ok := mo.size() == 1 and int(mo[0]["unit"]) == _eq_inf
	if ok:
		var ws := BattleSim.wall_snap(sim, int(mo[0]["x"]), int(mo[0]["y"]))
		ok = ws.z == sim.q_seg[0] and BattleSim.ladder_set_for(sim, _eq_inf, ws.z, ws.x, ws.y) == 0
	_check(ok, "a tap on planted ladders: the selected foot is ordered up them (%s)" % str(mo))
	var wp: Dictionary = battle.orders.wall_plan(_eq_inf)
	_check(str(wp.get("mode", "")) == "ladder", "the preview: up the planted ladders (%s)" % str(wp.get("mode", "")))
	sim.pending_orders.clear()
	battle.orders.refresh()
	sim.q_state[0] = BattleSim.Q_GROUND
	sim.q_seg[0] = -1


# Engines as equipment (docs/DESIGN.md "Artillery"): the Drop button for a
# selected battery; its engines left on the field, a tap on them with a
# foot unit selected sends that unit to take them up.
var _en_bat := -1
var _en_foot := -1
var _en_g := -1


## Targeting the works (2026-11-07; docs/design/ui.md "Targeting the works"): our stone battery alone selected, a tap
## on a tower (one with no unit's marker over it) gives it an attack order at the tower ("tower"), a tap on a wall
## stretch one at the stretch ("wall").
var _aw_bat := -1
var _aw_tw := -1
var _aw_sg := -1
var _aw_pt := Vector2i(-1, -1)


func _aw_clear(_sim, x: int, y: int) -> bool:
	return battle._pick_unit(Vector2(x, y) / 1024.0 * Battle.PX_PER_M) < 0


func _step_aw_tap_tower() -> void:
	var sim := battle.sim
	sim.pending_orders.clear()
	battle.orders.refresh()
	sim.q_state[0] = BattleSim.Q_GROUND
	battle.camera.zoom = Vector2(1, 1)
	for u in sim.n_units:
		if sim.u_side[u] == 0 and UT.cls(sim.u_type[u]) == UT.CLS_ART and not sim.is_tower(u):
			_aw_bat = u
			break
	for t in sim.tw_state.size():
		if sim.tw_state[t] == BattleSim.WS_STANDING and _aw_clear(sim, sim.tw_x[t], sim.tw_y[t]):
			_aw_tw = t
			break
	_check(_aw_bat >= 0 and _aw_tw >= 0, "targeting the works: our battery (%d) and a clear tower (%d)" % [_aw_bat, _aw_tw])
	if _aw_bat < 0 or _aw_tw < 0:
		return
	battle._select(_aw_bat)
	_focus(sim.tw_x[_aw_tw], sim.tw_y[_aw_tw])
	_gd_tap(Vector2(sim.tw_x[_aw_tw], sim.tw_y[_aw_tw]) / 1024.0 * Battle.PX_PER_M)


func _step_aw_check_tower() -> void:
	var ao := _eq_orders(BattleSim.ORDER_ATTACK)
	_check(ao.size() == 1 and int(ao[0]["unit"]) == _aw_bat and int(ao[0].get("tower", -1)) == _aw_tw,
		"targeting the works: a tap on a tower with our stone battery selected orders it at the tower (%s)" % str(ao))
	_check(battle.orders.value(_aw_bat, "gtarget") == BattleSim.TWR_TGT - _aw_tw, "the preview knows the tower target")
	var sim := battle.sim
	sim.pending_orders.clear()
	battle.orders.refresh()
	for sg in sim.ws_x0.size():
		var mp: Vector2i = BattleSim.seg_pt(sim, sg, BattleSim.seg_len(sim, sg) / 2)
		if sim.obs_kind(mp.x, mp.y) == MapGen.C_WALK and _aw_clear(sim, mp.x, mp.y):
			_aw_sg = sg
			_aw_pt = mp
			break
	_check(_aw_sg >= 0, "targeting the works: a clear wall stretch (%d)" % _aw_sg)
	if _aw_sg >= 0:
		_focus(_aw_pt.x, _aw_pt.y)


func _step_aw_tap_wall() -> void:
	if _aw_sg >= 0:
		_gd_tap(Vector2(_aw_pt.x, _aw_pt.y) / 1024.0 * Battle.PX_PER_M)


func _step_aw_check_wall() -> void:
	var ao := _eq_orders(BattleSim.ORDER_ATTACK)
	_check(ao.size() == 1 and int(ao[0]["unit"]) == _aw_bat and int(ao[0].get("wall", -1)) == _aw_sg,
		"targeting the works: a tap on a wall stretch with our stone battery selected orders it at the stretch (%s)" % str(ao))
	battle.sim.pending_orders.clear()
	battle.orders.refresh()


func _step_en_drop() -> void:
	var sim := battle.sim
	sim.pending_orders.clear()
	battle.orders.refresh()
	for u in sim.n_units:
		if sim.u_side[u] != 0:
			continue
		if sim.u_type[u] == UT.BOLT and _en_bat < 0:
			_en_bat = u
		elif sim.u_cls[u] == UT.CLS_INF and u != _eq_inf and _en_foot < 0:
			_en_foot = u
	_check(_en_bat >= 0 and _en_foot >= 0, "engines: a bolt battery and a foot unit of the player's")
	_en_g = sim.u_eg[_en_bat]
	battle._select(_en_bat)
	battle._refresh_actions()
	_check(battle.hud.drop_button.visible, "the Drop button shows for a selected battery")
	battle.hud.drop_button.pressed.emit()


func _step_en_check_drop() -> void:
	var sim := battle.sim
	var dr := _eq_orders(BattleSim.ORDER_DROP)
	_check(dr.size() == 1 and int(dr[0]["unit"]) == _en_bat, "Drop: the battery leaves its engines (%s)" % str(dr))
	sim.pending_orders.clear()
	battle.orders.refresh()
	# (Test set-up: the drop applied at once and the crews walked 40 m back.)
	sim._to_plain(_en_bat)
	var base: int = sim.u_slot_base[_en_bat]
	for k in sim.u_alive[_en_bat]:
		var i: int = sim.slot_soldier[base + k]
		sim.pos_y[i] += 40 * 1024
		sim.prev_y[i] = sim.pos_y[i]
	sim.u_ay[_en_bat] += 40 * 1024
	sim.u_dy[_en_bat] = sim.u_ay[_en_bat]
	sim._update_bounds()
	_check(sim.engines_free(_en_g), "the engines lie on the field, free")
	battle._select(_en_foot)
	var at: Vector2i = BattleSim.engines_at(sim, _en_g)
	_focus(at.x, at.y)


func _step_en_tap() -> void:
	var at: Vector2i = BattleSim.engines_at(battle.sim, _en_g)
	_gd_tap(Vector2(at.x, at.y) / 1024.0 * Battle.PX_PER_M)


func _step_en_check_tap() -> void:
	var po := _eq_orders(BattleSim.ORDER_PICKUP)
	_check(po.size() == 1 and int(po[0]["unit"]) == _en_foot and int(po[0].get("engines", -1)) == _en_g,
		"a tap on the engines with foot selected: it goes to take them up (%s)" % str(po))
	_check(battle.orders.value(_en_foot, "pick") == BattleSim.PICK_ENG + _en_g, "the preview knows the pick-up")


# Ammunition kinds and resupply (docs/DESIGN.md "Ammunition kinds",
# "Resupply: foraging and the ammunition wagon"): a field with a wood;
# archers carrying fire arrows stand in it; javelinmen beside a wagon.
var _rs_arch := -1
var _rs_wag := -1
var _rs_jav := -1


func _step_rs_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	var arch := Scenarios.unit(0, UT.ARCHER, 40, 80, 250, Scenarios.FACE_UP)
	arch["ak"] = UT.ammo_index("fire_arrows")
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 300, "height_m": 300, "ai_sides": [1], "orders": [], "units": [
		arch, Scenarios.unit(0, UT.index_of("wagon2"), 8, 160, 240, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.JAVELIN, 40, 160, 226, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.LIGHT, 60, 160, 60, Scenarios.FACE_DOWN)],
		"terrain": {"kind": 0, "woods": [[80, 250, 30, 22, 2]]}}
	battle.seed_value = 7
	root.add_child(battle)
	_rs_arch = 0
	_rs_wag = 1
	_rs_jav = 2


## The archers (a second kind: fire arrows) selected: the Ammo toggle shows
## "arrows"; a tap on it switches them to fire arrows.
func _step_rs_ammo() -> void:
	if not battle.paused:
		battle._toggle_pause()
	battle.sim.pending_orders.clear()
	battle.orders.refresh()
	battle._select(_rs_arch)
	_check(battle.hud.ammo_button.visible, "Ammo: shows for a unit with a second ammunition kind")
	_check(battle.hud.ammo_button.text.contains("arrows"), "Ammo: reads the standard kind first (%s)" % battle.hud.ammo_button.text)
	_check(battle.hud.forage_button.visible, "Forage: shows for missile troops standing in woods")
	_check(not battle.hud.refill_button.visible, "Refill: hidden away from a wagon")


func _step_rs_ammo_tap() -> void:
	_tap_control(battle.hud.ammo_button)


func _step_rs_check_ammo() -> void:
	var ao := _eq_orders(BattleSim.ORDER_AMMO)
	_check(ao.size() == 1 and int(ao[0]["unit"]) == _rs_arch and int(ao[0]["on"]) == 1,
		"a tap on Ammo: the archers switch to fire arrows (%s)" % str(ao))
	_check(battle.orders.value(_rs_arch, "akind") == 1, "the preview knows the kind")
	_check(battle.hud.ammo_button.text.contains("fire"), "Ammo now reads fire (%s)" % battle.hud.ammo_button.text)


func _step_rs_forage() -> void:
	_tap_control(battle.hud.forage_button)


func _step_rs_check_forage() -> void:
	var fo := _eq_orders(BattleSim.ORDER_FORAGE)
	_check(fo.size() == 1 and int(fo[0]["unit"]) == _rs_arch and int(fo[0]["on"]) == 1,
		"a tap on Forage: the archers make arrows in the wood (%s)" % str(fo))
	_check(battle.orders.value(_rs_arch, "forage") == 1, "the preview knows the foraging")
	_check(battle.hud.forage_button.text.contains("on"), "Forage reads on (%s)" % battle.hud.forage_button.text)
	# The javelinmen beside the wagon: Refill shows (no wood: no Forage, no
	# second kind: no Ammo); the wagon's crew: Drop.
	battle.sim.pending_orders.clear()
	battle.orders.refresh()
	battle._select(_rs_wag)
	_check(battle.hud.drop_button.visible, "Drop: shows for the wagon's crew")
	battle._select(_rs_jav)
	_check(battle.hud.refill_button.visible and not battle.hud.forage_button.visible and not battle.hud.ammo_button.visible,
		"javelinmen by the wagon: Refill only (refill %s forage %s ammo %s)" % [battle.hud.refill_button.visible,
			battle.hud.forage_button.visible, battle.hud.ammo_button.visible])


func _step_rs_wait() -> void:
	pass  # (the action row lays out the buttons shown)


func _step_rs_refill() -> void:
	_tap_control(battle.hud.refill_button)


func _step_rs_check_refill() -> void:
	var ro := _eq_orders(BattleSim.ORDER_REFILL)
	_check(ro.size() == 1 and int(ro[0]["unit"]) == _rs_jav and int(ro[0]["on"]) == 1,
		"a tap on Refill by the wagon: the javelinmen refill from it (%s)" % str(ro))
	_check(battle.orders.value(_rs_jav, "refill") == 1, "the preview knows the refill")


# Elephants (docs/DESIGN.md "Camels and elephants"): a unit of ours that
# starts broken runs amok at once; a heavy unit keeps the battle going.
func _step_el_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	var el := Scenarios.unit(0, UT.index_of("elephant"), 12, 150, 250, Scenarios.FACE_UP)
	el["morale_pct"] = 10
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 300, "height_m": 300, "ai_sides": [1], "orders": [], "units": [
		el, Scenarios.unit(0, UT.HEAVY, 100, 60, 260, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.LIGHT, 60, 150, 40, Scenarios.FACE_DOWN)],
		"terrain": {"kind": 0}}
	battle.seed_value = 7
	root.add_child(battle)


func _step_el_run() -> void:
	if battle.paused:
		battle._toggle_pause()
	if battle.sim.tick < 15:
		steps.push_front(_step_el_run)  # (until the beasts have broken and the button had its tick)


func _step_el_check_button() -> void:
	if not battle.paused:
		battle._toggle_pause()
	_check(battle.sim.u_amok[0] == 1, "the broken elephants run amok (tick %d)" % battle.sim.tick)
	battle._refresh_kill_button()
	_check(battle.hud.kill_button.visible, "Kill elephant: shows while our elephants run amok")
	battle.sim.pending_orders.clear()


func _step_el_tap() -> void:
	_tap_control(battle.hud.kill_button)


func _step_el_check_kill() -> void:
	var ko := _eq_orders(BattleSim.ORDER_KILL)
	_check(ko.size() == 1 and int(ko[0]["unit"]) == 0, "a tap on Kill elephant: the drivers' order (%s)" % str(ko))
	_check(not battle.hud.kill_button.visible, "Kill elephant hides once ordered")


# War dogs (docs/DESIGN.md "War dogs"): handlers selected show Release
# with their dogs; a tap arms it, a tap on an enemy unit releases the pack
# (ORDER_RELEASE); the pack comes out with a card of its own.
func _step_dog_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 300, "height_m": 300, "ai_sides": [1], "orders": [], "units": [
		Scenarios.unit(0, UT.index_of("dog_handlers"), 16, 150, 220, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.ARCHER, 80, 150, 160, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.HEAVY, 100, 40, 40, Scenarios.FACE_DOWN)],
		"terrain": {"kind": 0}}
	battle.seed_value = 7
	root.add_child(battle)


func _step_dog_select() -> void:
	if not battle.paused:
		battle._toggle_pause()
	_no_double_tap()
	var sim := battle.sim
	_focus(sim.u_cx[0], sim.u_cy[0] - 30 * 1024)
	var p := _unit_screen(0)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_dog_check_button() -> void:
	_check(battle.selection.size() == 1 and battle.selection[0] == 0, "the handlers are selected (%s)" % str(battle.selection))
	_check(battle.hud.release_button.visible and battle.hud.release_button.text.contains("32"),
		"Release shows with the 32 dogs (%s)" % battle.hud.release_button.text)
	var pk: int = battle.sim.u_pack[0]
	_check(pk >= 0 and not (battle.hud._cards[pk] as Button).visible, "the pack has no card while with its handlers")


func _step_dog_arm() -> void:
	_tap_control(battle.hud.release_button)


func _step_dog_check_armed() -> void:
	_check(battle.release_armed and battle.hud.release_button.button_pressed,
		"a tap on Release arms it (%s)" % battle.hud.release_button.text)


func _step_dog_tap_enemy() -> void:
	_no_double_tap()
	var p := _unit_screen(1)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_dog_check_order() -> void:
	var ro := _eq_orders(BattleSim.ORDER_RELEASE)
	_check(ro.size() == 1 and int(ro[0]["unit"]) == 0 and int(ro[0]["target"]) == 1,
		"a tap on the archers: the pack is released at them (%s)" % str(ro))
	_check(not battle.release_armed and _eq_orders(BattleSim.ORDER_ATTACK).is_empty(),
		"the tap released, it did not order an attack")
	battle.sim.step()
	battle.hud.update_cards(battle.sim)
	battle._refresh_actions()


func _step_dog_check_out() -> void:
	var sim := battle.sim
	var pk: int = sim.u_pack[0]
	_check(sim.u_state[pk] == BattleSim.U_READY and sim.u_alive[pk] == 32 and sim.u_target[pk] == 1,
		"the pack is out after the step: 32 dogs at the archers (state %d)" % sim.u_state[pk])
	_check((battle.hud._cards[pk] as Button).visible, "the pack's card shows once it is loose")
	_check(not battle.hud.release_button.visible, "Release hides while the pack is out")


# A fleet at the shore (2026-11-05; docs/design/battle_sim.md "A fleet at the shore (as built)"): the defenders'
# frigate off the quay; a tap on her card selects her and shows the Land chip with her party's men; a tap on it
# queues ORDER_LAND; after the step her party is on the water with a card of its own and the chip is dimmed.
var _ship_u := -1


func _step_ship_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.custom_scenario = Scenarios.shore_battle(1, 0, [0])
	battle.player_side = 1
	battle.seed_value = 7
	root.add_child(battle)


func _step_ship_select() -> void:
	if not battle.paused:
		battle._toggle_pause()
	var sim := battle.sim
	_ship_u = sim.sh_unit[0] if sim.shp_on != 0 else -1
	if _ship_u >= 0:
		_tap_control(battle.hud._cards[_ship_u])


func _step_ship_check_chip() -> void:
	_check(_ship_u >= 0 and battle.selection.size() == 1 and battle.selection[0] == _ship_u,
		"a tap on the frigate's card selects her (%s)" % str(battle.selection))
	var lb = battle.hud.land_button
	_check(lb.visible and not lb.disabled and lb.text.contains("50"), "the Land chip shows, lit, with her 50 men (%s)" % lb.text)


func _step_ship_land() -> void:
	_tap_control(battle.hud.land_button)


func _step_ship_check_order() -> void:
	var lo := _eq_orders(BattleSim.ORDER_LAND)
	_check(lo.size() == 1 and int(lo[0]["unit"]) == _ship_u, "a tap on Land queues her ORDER_LAND (%s)" % str(lo))
	var sim := battle.sim
	sim.step()
	battle.hud.update_cards(sim)
	battle._refresh_actions()
	var p: int = sim.sh_party[sim.u_ship[_ship_u]]
	_check(sim.u_state[p] == BattleSim.U_READY and sim.u_wet[p] > 0 and (battle.hud._cards[p] as Button).visible,
		"after the step her party is on the water with a card of its own")
	_check(battle.hud.land_button.disabled, "the Land chip is dimmed once her party is ashore (%s)" % battle.hud.land_button.text)


# ---------------------------------------------------------- field works ---

func _fw_screen(x_m: float, y_m: float) -> Vector2:
	return _world_to_screen(Vector2(x_m, y_m) * Battle.PX_PER_M)


func _fw_piece(k: int) -> int:
	var sim := battle.sim
	for q in sim.n_eq:
		if sim.q_kind[q] == k and sim.q_side[q] == 0 and sim.q_state[q] == BattleSim.Q_FIXED:
			return q
	return -1


## Wait (up to ~3 s) until the sim has applied the view's orders (the
## deployment steps a tick at a time at the battle's pace).
var _fw_tries := 0


func _step_fw_settle() -> void:
	var busy := false
	for o in battle.sim.pending_orders:
		if int(o["player"]) < 50:
			busy = true
	if busy and _fw_tries < 300:
		_fw_tries += 1
		steps.push_front(_step_fw_settle)
		return
	_fw_tries = 0
	battle.works.refresh()
	battle._refresh_works_palette()


func _step_fw_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 300, "height_m": 300, "ai_sides": [1], "orders": [], "units": [
		Scenarios.unit(0, UT.HEAVY, 100, 150, 230, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.HEAVY, 100, 150, 60, Scenarios.FACE_DOWN)],
		"terrain": {"kind": 0}, "deploy_time": 120, "stakes": [2, 0], "caltrops": [1, 0]}
	battle.seed_value = 7
	root.add_child(battle)


func _step_fw_check_palette() -> void:
	_focus(150 * 1024, 200 * 1024)
	var h = battle.hud
	_check(battle.sim.phase == BattleSim.PHASE_DEPLOY and h.works_panel.visible
		and (h.works_buttons["stakes"] as Button).text == "Stakes 2" and (h.works_buttons["caltrops"] as Button).text == "Caltrops 1",
		"field works palette in the deployment (%s, %s)" % [(h.works_buttons["stakes"] as Button).text,
		(h.works_buttons["caltrops"] as Button).text])


func _step_fw_arm_stakes() -> void:
	_tap_control(battle.hud.works_buttons["stakes"])


func _step_fw_drag_begin() -> void:
	_check(battle.works_mode == "stakes", "Stakes armed (%s)" % battle.works_mode)
	_no_double_tap()
	_touch(0, _fw_screen(135, 195), true)


func _step_fw_drag_move() -> void:
	for k in 5:
		_drag(0, _fw_screen(135 + 6 * (k + 1), 195), Vector2(6, 0))


func _step_fw_drag_end() -> void:
	_touch(0, _fw_screen(165, 195), false)


func _step_fw_check_line() -> void:
	var sim := battle.sim
	var q := _fw_piece(BattleSim.EQ_STAKES)
	_check(q >= 0 and absi(sim.q_x[q] / 1024 - 150) <= 1 and absi(sim.q_y[q] / 1024 - 195) <= 1 and sim.q_face[q] == 768,
		"a stakes line dragged along the field, facing the enemy (%s)" % ("none" if q < 0 else "%d,%d face %d" % [
			sim.q_x[q] / 1024, sim.q_y[q] / 1024, sim.q_face[q]]))
	_check((battle.hud.works_buttons["stakes"] as Button).text == "Stakes 1", "one stakes line left to place")


func _step_fw_tap_turn() -> void:
	_no_double_tap()
	var p := _fw_screen(150, 195)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_fw_check_turn() -> void:
	var sim := battle.sim
	var q := _fw_piece(BattleSim.EQ_STAKES)
	_check(q >= 0 and sim.q_face[q] == 896 and sim.works_count(0, BattleSim.EQ_STAKES) == Vector2i(1, 1),
		"a second tap on it turns it an eighth (face %d)" % (sim.q_face[q] if q >= 0 else -1))


func _step_fw_arm_remove() -> void:
	_tap_control(battle.hud.works_buttons["remove"])


func _step_fw_tap_remove() -> void:
	_check(battle.works_mode == "remove", "Remove armed")
	_no_double_tap()
	var p := _fw_screen(150, 195)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_fw_check_remove() -> void:
	_check(_fw_piece(BattleSim.EQ_STAKES) < 0 and battle.sim.works_count(0, BattleSim.EQ_STAKES) == Vector2i(2, 0),
		"Remove takes it back (%s)" % str(battle.sim.works_count(0, BattleSim.EQ_STAKES)))


func _step_fw_arm_caltrops() -> void:
	_tap_control(battle.hud.works_buttons["caltrops"])


func _step_fw_tap_caltrops() -> void:
	_no_double_tap()
	var p := _fw_screen(120, 205)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_fw_check_caltrops() -> void:
	var q := _fw_piece(BattleSim.EQ_CALTROPS)
	_check(q >= 0 and absi(battle.sim.q_x[q] / 1024 - 120) <= 1, "a caltrop field placed by a tap")
	_check(battle.works.visible, "the works layer draws")


func _step_fw_ready() -> void:
	_tap_control(battle.hud.ready_button)


func _step_fw_check_ready() -> void:
	_check(battle.sim.phase == BattleSim.PHASE_BATTLE and not battle.hud.works_panel.visible
		and _fw_piece(BattleSim.EQ_CALTROPS) >= 0, "ready: the battle starts with the caltrops in place, the palette gone")


func _step_done() -> void:
	print("RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(0 if failures == 0 else 1)


# ---------------------------------------------- ordering into crowds ---

var _cr_seq := 0
var _cr_a := -1   # selected unit
var _cr_b := -1   # another friendly unit


func _pending_of(kind: int, unit: int) -> int:
	var n := 0
	for o in battle.sim.pending_orders:
		if int(o["type"]) == kind and int(o["unit"]) == unit:
			n += 1
	return n


func _cr_tap_at(u: int) -> void:
	_no_double_tap()
	var p := _unit_screen(u)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_cr_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.scenario_id = "skirmish"
	battle.seed_value = 7
	root.add_child(battle)


func _step_cr_select() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	_cr_a = -1
	_cr_b = -1
	for u in sim.n_units:
		if sim.u_side[u] == 0 and sim.u_state[u] == BattleSim.U_READY:
			if _cr_a < 0:
				_cr_a = u
			elif _cr_b < 0:
				_cr_b = u
	_check(battle.selection.is_empty(), "crowd: nothing selected at the start")
	_cr_tap_at(_cr_a)


func _step_cr_tap_friend() -> void:
	_check(battle.selection == [_cr_a], "crowd: with nothing selected a tap selects (%s)" % str(battle.selection))
	_focus(sim_cx(_cr_b), sim_cy(_cr_b))
	_cr_tap_at(_cr_b)


func sim_cx(u: int) -> int:
	return battle.sim.u_cx[u]


func sim_cy(u: int) -> int:
	return battle.sim.u_cy[u]


func _step_cr_check_friend() -> void:
	_check(battle.selection == [_cr_a], "crowd: a tap on another friendly unit keeps the selection (%s)" % str(battle.selection))
	_check(_pending_of(BattleSim.ORDER_MOVE, _cr_a) == 1, "crowd: ... and gives the selected unit a move order")
	battle.sim.pending_orders.clear()


func _loose_beside_marker(u: int) -> Vector2:
	# 1.5 marker radii sideways from the marker's centre: inside the loose
	# hit circle (1.7x mouse, 2.3x touch), outside the tight one (1.0x).
	var r := maxf(Overlay.MARKER_MIN_R, Overlay.MARKER_SCREEN_R / battle.camera.zoom.x)
	return battle.marker_screen(u) + Vector2(1.5 * r * battle.camera.zoom.x, 0.0)


func _step_cr_long() -> void:
	# Selection [a]; a tap just beside b's marker (loose radius) selects b.
	_check(battle.selection == [_cr_a], "marker: a is selected (%s)" % str(battle.selection))
	battle.sim.pending_orders.clear()
	_cr_seq = battle.sim._order_seq
	battle._tap(_loose_beside_marker(_cr_b), false)


func _step_cr_check_long() -> void:
	_check(battle.selection == [_cr_b], "marker: a tap within the loose radius of a friend's marker selects it, with a selection (%s)" % str(battle.selection))
	_check(_pending_of(BattleSim.ORDER_MOVE, _cr_a) == 0 and _pending_of(BattleSim.ORDER_MOVE, _cr_b) == 0, "marker: ... and orders nothing")


## A point (world px) on unit u's footprint away from its marker: half way
## from its centre to the back of its box, so outside the loose marker radius
## (the marker floats 2.2 radii above the centre, the loose radius is at most
## 2.3) yet inside the tight pick (the box itself).
func _footprint_point(u: int) -> Vector2:
	var sim := battle.sim
	var y: int = sim.u_cy[u] + (sim.u_maxy[u] - sim.u_cy[u]) / 2
	return Vector2(sim.u_cx[u], y) / 1024.0 * Battle.PX_PER_M


## The footprint point's preconditions: on u's own box, off every loose marker.
func _check_footprint_point(u: int, w: Vector2, what: String) -> void:
	_check(battle._pick_unit(w, true) == u, "%s: the point is on the unit's footprint" % what)
	_check(battle._marker_unit(w, battle._marker_hit_r()) < 0, "%s: the point is away from every marker (loose radius)" % what)


func _step_cr_dbl() -> void:
	# A double tap on a friend's body (away from its marker) selects it.
	# battle._tap takes viewport coordinates (the canvas transform alone; the
	# window's stretch is already undone in the events it gets).
	_focus(sim_cx(_cr_a), sim_cy(_cr_a))
	var w := _footprint_point(_cr_a)
	_check_footprint_point(_cr_a, w, "double tap")
	battle._tap(battle.world_to_screen(w), true)


func _step_cr_check_dbl() -> void:
	_check(battle.selection == [_cr_a], "double tap on a friend's footprint selects it (%s)" % str(battle.selection))
	battle.sim.pending_orders.clear()


func _step_cr_foot() -> void:
	# Selection [a]; a plain tap on b's body (away from its marker) is a move.
	_focus(sim_cx(_cr_b), sim_cy(_cr_b))
	_no_double_tap()
	var w := _footprint_point(_cr_b)
	_check_footprint_point(_cr_b, w, "footprint tap")
	var p := _world_to_screen(w)  # window coordinates: a real touch event
	_touch(0, p, true)
	_touch(0, p, false)


func _step_cr_check_foot() -> void:
	_check(battle.selection == [_cr_a], "footprint away from the marker keeps the selection (%s)" % str(battle.selection))
	_check(_pending_of(BattleSim.ORDER_MOVE, _cr_a) == 1, "... and is a move order for the selected unit")
	battle.sim.pending_orders.clear()
	battle._select(_cr_b)  # (the steps below expect b selected)


func _step_cr_tap_enemy() -> void:
	var sim := battle.sim
	var e := -1
	for u in sim.n_units:
		if sim.u_side[u] == 1 and sim.u_state[u] == BattleSim.U_READY:
			e = u
			break
	_focus(sim.u_cx[e], sim.u_cy[e])
	_cr_tap_at(e)
	_cr_a = e  # (reused below as the target)


func _step_cr_check_enemy() -> void:
	_check(_pending_of(BattleSim.ORDER_ATTACK, _cr_b) == 1, "crowd: a tap on an enemy attacks it")
	battle.sim.pending_orders.clear()


func _step_cr_tap_ground() -> void:
	_no_double_tap()
	var sim := battle.sim
	var g := Vector2(sim.u_ax[_cr_b] - 40 * 1024, sim.u_ay[_cr_b] + 30 * 1024)
	_focus(int(g.x), int(g.y))
	var p := _world_to_screen(g / 1024.0 * Battle.PX_PER_M)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_cr_check_ground() -> void:
	_check(_pending_of(BattleSim.ORDER_MOVE, _cr_b) == 1, "crowd: a tap on empty ground moves")


# ------------------------------------------------------------- undo ---

var _ud := {}   # unit -> {order, dx, dy, dface, files} recorded before the group move
var _ud_units: Array = []


func _ud_snap(u: int) -> Dictionary:
	var d := {}
	for k in ["order", "dx", "dy", "dface", "files"]:
		d[k] = battle.orders.value(u, k)
	return d


func _ud_same() -> bool:
	for u in _ud_units:
		if _ud_snap(u) != _ud[u]:
			return false
	return true


func _step_ud_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.scenario_id = "skirmish"
	battle.seed_value = 7
	root.add_child(battle)


func _step_ud_move() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	_ud_units = []
	for u in sim.n_units:
		if sim.u_side[u] == 0 and sim.u_state[u] == BattleSim.U_READY and _ud_units.size() < 2 \
				and UT.stat(sim.u_type[u], "fixed") == 0:
			_ud_units.append(u)
	_check(battle._undo_stack.is_empty() and not battle.hud.undo_button.visible, "undo: nothing to undo at the start, button hidden")
	# Empty stack: Undo does nothing.
	var pc: int = battle.orders.pending_count()
	battle._undo()
	_check(battle.orders.pending_count() == pc, "undo: an empty stack issues nothing")
	# Give each unit a move order (batch 1).
	for u in _ud_units:
		battle._queue(BattleSim.make_move_order(0, u, sim.u_ax[u] + 15 * 1024, sim.u_ay[u] - 25 * 1024, 300, BattleSim.files_to_width(10, sim.u_type[u]), 0))
	_ud = {}
	for u in _ud_units:
		_ud[u] = _ud_snap(u)
	_check(_ud[_ud_units[0]]["order"] == BattleSim.O_MOVE, "undo: the first move is predicted")
	battle.selection = []
	for u in _ud_units:
		battle._toggle_in_selection(u)


func _step_ud_group() -> void:
	_check(battle._undo_stack.size() == 1 and battle.hud.undo_button.visible, "undo: one batch recorded, the button shows")
	var sim := battle.sim
	battle._group_move(Vector2(sim.u_ax[_ud_units[0]] + 40 * 1024, sim.u_ay[_ud_units[0]] + 10 * 1024), false)


func _step_ud_check_group() -> void:
	_check(battle._undo_stack.size() == 2, "undo: the group move is one batch for both units (%d batches)" % battle._undo_stack.size())
	_check(not _ud_same(), "undo: the group move changed the orders")
	var n: int = (battle._undo_stack.back()["recs"] as Array).size()
	_check(n == _ud_units.size(), "undo: ... recording each unit once (%d)" % n)
	battle.hud.undo_button.pressed.emit()  # the bar button


func _step_ud_key() -> void:
	_check(_ud_same(), "undo: the Undo button restores every unit's destination / facing / frontage")
	_check(battle._undo_stack.size() == 1, "undo: one batch popped")
	# Ctrl+Z pops the first batch (back to no order: a hold at the centre).
	_key(KEY_Z, {"ctrl": true})


func _step_ud_check_key() -> void:
	_check(battle._undo_stack.is_empty(), "undo: Ctrl+Z popped the last batch")
	var u: int = _ud_units[0]
	# (a move to where it stands is a re-form in place: no order left)
	_check(battle.orders.value(u, "order") == BattleSim.O_NONE or (battle.orders.value(u, "dx") == battle.sim.u_cx[u] \
		and battle.orders.value(u, "dy") == battle.sim.u_cy[u]), "undo: a unit that had no order holds at its centre (%s: %d,%d vs %d,%d)" % [battle.orders.value(u, "order"), battle.orders.value(u, "dx"), battle.orders.value(u, "dy"), battle.sim.u_cx[u], battle.sim.u_cy[u]])
	_check(not battle.hud.undo_button.visible, "undo: the button hides when the stack is empty")


func _step_ud_button() -> void:
	var n: int = battle.orders.pending_count()
	_key(KEY_Z, {"ctrl": true})
	_ud_n = n


var _ud_n := 0


func _step_ud_check_button() -> void:
	_check(battle.orders.pending_count() == _ud_n, "undo: Ctrl+Z with an empty stack does nothing")
	# The button hides after UNDO_SHOW_SEC but Ctrl+Z still works.
	var u: int = _ud_units[0]
	battle._queue(BattleSim.make_halt_order(0, u))


func _step_ud_empty() -> void:
	_check(battle._undo_stack.size() == 1 and battle.hud.undo_button.visible, "undo: a halt is a batch")
	battle._undo_t = 0.001  # (let the timer run out)


func _step_ud_check_empty() -> void:
	_check(not battle.hud.undo_button.visible and battle._undo_stack.size() == 1, "undo: the button hides after the timer, the stack keeps the batch")


func _screen_w(u: int) -> Vector2:
	return Vector2(battle.sim.u_cx[u], battle.sim.u_cy[u]) / 1024.0 * Battle.PX_PER_M


# ------------------------------------------------- campaign battle Leave ---

var _lv_exits := 0


func _step_lv_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 300, "height_m": 300, "ai_sides": [], "orders": [], "units": [
		Scenarios.unit(0, UT.HEAVY, 100, 150, 220, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.HEAVY, 100, 150, 80, Scenarios.FACE_DOWN)],
		"terrain": {"kind": 0}}
	battle.seed_value = 7
	battle.campaign_mode = true
	_lv_exits = 0
	battle.exit_requested.connect(func(): _lv_exits += 1)
	root.add_child(battle)


func _step_lv_early() -> void:
	_check(battle.leave_grace > 0.0, "the Leave grace runs (%.2f s left)" % battle.leave_grace)
	_tap_control(battle.hud.menu_button)


func _step_lv_check_early() -> void:
	_check(battle.leave_dialog == null and _lv_exits == 0 and battle.is_inside_tree(),
		"a Leave tap in the first %d s does nothing" % int(Battle.LEAVE_GRACE_SEC))
	battle.leave_grace = 0.0  # (the seconds pass)
	_tap_control(battle.hud.menu_button)


func _step_lv_check_ask() -> void:
	var d: Control = battle.leave_dialog
	_check(d != null and d.visible and _lv_exits == 0, "then Leave asks in a modal")
	var txt := ""
	if d != null:
		txt = battle._leave_text.text
		_tap_control(d.find_child("leave_stay", true, false) as Control)
	_check(txt.begins_with("Your army withdraws"), "the modal says what leaving costs (%s)" % txt)


func _step_lv_check_stay() -> void:
	_check(not battle.leave_dialog.visible and _lv_exits == 0 and battle.sim.winner < 0, "Stay keeps the battle")
	_tap_control(battle.hud.menu_button)


func _step_lv_check_ask2() -> void:
	_check(battle.leave_dialog.visible, "Leave asks again")
	_tap_control(battle.leave_dialog.find_child("leave_go", true, false) as Control)


func _step_lv_check_left() -> void:
	_check(_lv_exits == 1, "Leave then Leave exits (%d exit requests)" % _lv_exits)


# ---------------------------------------------------- heroes and agents ---

var _ch_a := -1  # our assassin
var _ch_b := -1  # the enemy battery


func _step_ch_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 300, "height_m": 300, "ai_sides": [], "orders": [], "units": [
		Scenarios.unit(0, UT.HEAVY, 100, 150, 220, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.BOLT, 16, 150, 120, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.HEAVY, 100, 60, 60, Scenarios.FACE_DOWN)],
		"chars": [[{"key": "assassin", "name": "Assassin"}], []],
		"terrain": {"kind": 0}}
	battle.seed_value = 7
	root.add_child(battle)


func _step_ch_select() -> void:
	if not battle.paused:
		battle._toggle_pause()
	var sim := battle.sim
	_ch_a = -1
	_ch_b = -1
	for u in sim.n_units:
		if sim.u_char[u] == UT.CK_ASSASSIN and sim.u_side[u] == 0:
			_ch_a = u
		if sim.u_side[u] == 1 and sim.u_eg[u] >= 0:
			_ch_b = u
	_check(_ch_a >= 0 and _ch_b >= 0, "the assassin (%d) and the enemy battery (%d)" % [_ch_a, _ch_b])
	battle._select(_ch_a)
	battle._refresh_actions()


func _step_ch_check_buttons() -> void:
	var cb: Dictionary = battle.hud.char_buttons
	_check((cb["sabotage"] as Button).visible and (cb["attempt"] as Button).visible   # (.visible: the chips may sit under More)
		and not (cb["parley"] as Button).visible, "the assassin selected: Sabotage and Attempt in the order row, no Parley")
	_key(KEY_P, {"shift": true})


func _step_ch_check_refused() -> void:
	_check(battle.char_armed == 0 and battle.overlay._flash_text == "Cannot: only a diplomat",
		"Shift+P (Parley) for an assassin: refused with the reason (%s)" % battle.overlay._flash_text)
	_check(battle.paused, "(Shift+P is not Pause)")
	_key(KEY_T)


func _step_ch_check_key() -> void:
	_check(battle.char_armed == BattleSim.ORDER_ATTEMPT and (battle.hud.char_buttons["attempt"] as Button).button_pressed,
		"T arms Attempt (%d)" % battle.char_armed)
	_tap_control(battle.hud.char_buttons["sabotage"])


func _step_ch_check_armed() -> void:
	var b: Button = battle.hud.char_buttons["sabotage"]
	_check(battle.char_armed == BattleSim.ORDER_SABOTAGE and b.button_pressed and b.text == "Sabotage: tap"
		and not (battle.hud.char_buttons["attempt"] as Button).button_pressed, "the Sabotage button arms it instead (%s)" % b.text)
	_no_double_tap()
	var sim := battle.sim
	_focus(sim.u_cx[_ch_b], sim.u_cy[_ch_b] + 40 * 1024)
	var p := _unit_screen(_ch_b)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_ch_check_order() -> void:
	var so := _eq_orders(BattleSim.ORDER_SABOTAGE)
	_check(so.size() == 1 and int(so[0]["unit"]) == _ch_a and int(so[0]["eg"]) == battle.sim.u_eg[_ch_b],
		"a tap on the battery: the assassin is sent to sabotage it (%s)" % str(so))
	_check(battle.char_armed == 0 and _eq_orders(BattleSim.ORDER_ATTACK).is_empty(), "the tap gave no attack order")


# ------------------------------------------------------------ waypoints ---

var _wp_u := -1
var _wp_spots: Array = []     # window positions of empty ground
var _wp_q0 := PackedInt32Array()
var _wp_n0 := 0
var _wp_face_exp := 768       # the facing a Shift + right drag's line gives (up for a level line)


func _wp_count(u: int) -> int:
	return battle.orders.wp_of(u).size() / BattleSim.WP_K


func _wp_appends() -> int:
	var n := 0
	for o in battle.sim.pending_orders:
		if int(o["type"]) == BattleSim.ORDER_MOVE and int(o.get("append", 0)) != 0:
			n += 1
	return n


func _wp_dot_screen(u: int, i: int) -> Vector2:
	var ch: Array = battle.orders.chain(u)
	var at: Vector2i = (ch[i] as Dictionary)["at"]
	return _world_to_screen(Vector2(at) / 1024.0 * Battle.PX_PER_M)


func _step_wp_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.scenario_id = "skirmish"
	battle.seed_value = 7
	root.add_child(battle)


func _step_wp_toggle() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	_wp_u = -1
	for u in sim.n_units:
		if sim.u_side[u] == 0 and sim.u_state[u] == BattleSim.U_READY and UT.cls(sim.u_type[u]) == UT.CLS_INF:
			_wp_u = u
			break
	battle._select(_wp_u)
	_focus(sim.u_cx[_wp_u], sim.u_cy[_wp_u] - 40 * 1024)
	_check(battle.hud.waypoints_button.visible and not battle.waypoint_mode, "waypoints: the Waypoints toggle shows on the command bar, off")
	battle.hud.waypoints_button.pressed.emit()
	_check(battle.waypoint_mode and battle.hud.waypoints_button.button_pressed, "waypoints: the toggle turns on, lit")
	_wp_spots = []
	for fx in [0.0, 0.25, 0.5]:
		_wp_spots.append(_vp_to_window(_rm_empty_spot(fx)))


func _wp_tap(i: int) -> void:
	_no_double_tap()
	var p: Vector2 = _wp_spots[i]
	_touch(0, p, true)
	_touch(0, p, false)


func _step_wp_tap1() -> void:
	_wp_tap(0)


func _step_wp_tap2() -> void:
	_check(battle.orders.value(_wp_u, "order") == BattleSim.O_MOVE and _wp_count(_wp_u) == 0,
		"waypoints: the first tap with no move under way is the move (%d queued)" % _wp_count(_wp_u))
	_wp_tap(1)


func _step_wp_tap3() -> void:
	_wp_tap(2)


func _step_wp_check_touch() -> void:
	var u := _wp_u
	_check(_wp_count(u) == 2 and _wp_appends() == 3, "waypoints: two more taps add two stops (%d queued, %d append orders)" % [_wp_count(u), _wp_appends()])
	var ch: Array = battle.orders.chain(u)
	_check(ch.size() == 3, "waypoints: the chain preview has a numbered stop a tap (%d)" % ch.size())
	if ch.size() == 3:
		var ok := true
		for i in 3:
			var at: Vector2i = (ch[i] as Dictionary)["at"]
			var want: Vector2 = battle._screen_to_world(_root_from_window(_wp_spots[i])) / Battle.PX_PER_M * 1024.0
			ok = ok and Vector2(at).distance_to(want) < 2.0 * 1024.0
		_check(ok, "waypoints: the stops are where the taps were")
		var lg: PackedInt32Array = (ch[2] as Dictionary)["pts"]
		var a: Vector2i = (ch[1] as Dictionary)["at"]
		_check(lg.size() >= 4 and lg[0] == a.x and lg[1] == a.y, "waypoints: each leg starts at the stop before")
		# The last stop faces from the stop before (the direction of travel).
		var b: Vector2i = (ch[2] as Dictionary)["at"]
		var want_f := int(round(atan2(b.y - a.y, b.x - a.x) * 1024.0 / TAU)) & 1023
		var df := absi(((int((ch[2] as Dictionary)["face"]) - want_f + 512) & 1023) - 512)
		_check(df <= 2, "waypoints: a stop faces the way from the stop before (%d off)" % df)
	battle.overlay.queue_redraw()


func _step_wp_tap_dot() -> void:
	_wp_q0 = battle.orders.wp_of(_wp_u)
	_no_double_tap()
	var p := _wp_dot_screen(_wp_u, 1)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_wp_check_dot() -> void:
	var q: PackedInt32Array = battle.orders.wp_of(_wp_u)
	_check(_wp_count(_wp_u) == 1 and q.size() == BattleSim.WP_K and q[0] == _wp_q0[BattleSim.WP_K] and q[1] == _wp_q0[BattleSim.WP_K + 1],
		"waypoints: a tap on stop 2 with Waypoints on takes it out, stop 3 stays (%d queued)" % _wp_count(_wp_u))
	_check(battle.orders.value(_wp_u, "order") == BattleSim.O_MOVE, "waypoints: ... the current move stays")


func _step_wp_sel_change() -> void:
	for u in battle.sim.n_units:
		if battle.sim.u_side[u] == 0 and u != _wp_u and battle.sim.u_state[u] == BattleSim.U_READY:
			battle._select(u)
			break


func _step_wp_check_sel_off() -> void:
	_check(not battle.waypoint_mode and not battle.hud.waypoints_button.button_pressed, "waypoints: the toggle goes off when the selection changes")
	battle._select(_wp_u)
	battle.hud.waypoints_button.pressed.emit()


func _step_wp_two_finger() -> void:
	_check(battle.waypoint_mode, "waypoints: on again")
	_no_double_tap()
	var c := _vp_to_window(Vector2(500, 260))
	_touch(0, c - Vector2(50, 0), true)
	_touch(1, c + Vector2(50, 0), true)
	_touch(0, c - Vector2(50, 0), false)
	_touch(1, c + Vector2(50, 0), false)


func _step_wp_check_two_finger() -> void:
	_check(not battle.waypoint_mode, "waypoints: a two-finger tap turns it off")
	battle._select(_wp_u)


func _step_wp_shift_right() -> void:
	_wp_n0 = _wp_count(_wp_u)
	battle._last_rtap_time = -10.0
	var p := _rm_empty_spot(0.6)
	_mouse(p, true, {"shift": true}, MOUSE_BUTTON_RIGHT)
	_mouse(p, false, {"shift": true}, MOUSE_BUTTON_RIGHT)


func _step_wp_check_shift_right() -> void:
	_check(_wp_count(_wp_u) == _wp_n0 + 1 and battle.orders.value(_wp_u, "order") == BattleSim.O_MOVE,
		"waypoints: Shift + right click adds a stop (%d -> %d)" % [_wp_n0, _wp_count(_wp_u)])
	_check(not battle._rmb_shift, "waypoints: ... and the next right click is an ordinary move again")
	_wp_n0 = _wp_count(_wp_u)


func _step_wp_shift_rdrag() -> void:
	var a := _rm_empty_spot(0.3)
	var b := a + Vector2(80, 0)
	# The facing the line gives: perpendicular to its ground (up for left to right on screen; the oblique view's
	# ground may slope under it).
	var inv := root.get_final_transform().affine_inverse()
	var dw := battle._screen_to_world(inv * b) - battle._screen_to_world(inv * a)
	_wp_face_exp = int(round(atan2(-dw.x, dw.y) * 1024.0 / TAU)) & 1023
	_mouse(a, true, {"shift": true}, MOUSE_BUTTON_RIGHT)
	for k in range(1, 6):
		_rm_mouse_move_r(a.lerp(b, k / 5.0), (b - a) / 5.0)
	_check(battle.overlay.preview_on and battle._wp_append(), "waypoints: Shift + right drag shows the line preview from the chain's end")
	_mouse(b, false, {"shift": true}, MOUSE_BUTTON_RIGHT)


func _step_wp_check_shift_rdrag() -> void:
	var q: PackedInt32Array = battle.orders.wp_of(_wp_u)
	var ok := _wp_count(_wp_u) == _wp_n0 + 1
	if ok:
		# A line waypoint: the drag's facing (left to right on screen faces up) and its frontage.
		var k := (_wp_count(_wp_u) - 1) * BattleSim.WP_K
		ok = absi(((q[k + 2] - _wp_face_exp + 512) & 1023) - 512) <= 8 and q[k + 3] > 4 * 1024
	_check(ok, "waypoints: Shift + right drag adds a line stop with the line's facing and frontage (%d -> %d)" % [_wp_n0, _wp_count(_wp_u)])
	_check(battle.orders.chain(_wp_u).size() == _wp_count(_wp_u) + 1, "waypoints: ... drawn as a stop of the chain")
	_wp_q0 = battle.orders.wp_of(_wp_u)
	_wp_n0 = _wp_count(_wp_u)


func _step_wp_shift_left_dot() -> void:
	var p := _wp_dot_screen(_wp_u, _wp_n0)  # the last stop
	_mouse(_root_from_window(p), true, {"shift": true})
	_mouse(_root_from_window(p), false, {"shift": true})


func _step_wp_check_shift_left() -> void:
	_check(_wp_count(_wp_u) == _wp_n0 - 1, "waypoints: Shift + left click on a dot takes that stop out (%d -> %d)" % [_wp_n0, _wp_count(_wp_u)])
	_check(battle.selection == [_wp_u], "waypoints: ... and does not change the selection")


func _step_wp_undo() -> void:
	battle._undo()


func _step_wp_check_undo() -> void:
	_check(battle.orders.wp_of(_wp_u) == _wp_q0, "waypoints: Undo puts the removed stop back (%d queued)" % _wp_count(_wp_u))


var _wp_popq := PackedInt32Array()


func _step_wp_pop_halt() -> void:
	# Let the sim walk to the first stop and pop it, then halt and undo.
	var sim := battle.sim
	var pops0: int = sim.stat_wp_pop
	for i in 3000:
		sim.step()
		if sim.stat_wp_pop > pops0:
			break
	battle.orders.refresh()
	_check(sim.stat_wp_pop > pops0, "waypoints: the sim popped a stop into the move")
	_wp_popq = battle.orders.wp_of(_wp_u)
	battle._select(_wp_u)
	battle._halt()
	_check(_wp_count(_wp_u) == 0, "waypoints: a Halt drops the queue (predicted)")
	battle._undo()


func _step_wp_check_pop_undo() -> void:
	_check(battle.orders.wp_of(_wp_u) == _wp_popq and battle.orders.value(_wp_u, "order") == BattleSim.O_MOVE,
		"waypoints: Undo of the Halt restores the move and the queue as it was after the pop (%d queued)" % _wp_count(_wp_u))


# ----------------------------------- confirm orders: the placement tool ---

var _pl_u := -1
var _pl_u2 := -1
var _pl_orders := 0
var _pl_c0 := Vector2.ZERO
var _pl_len0 := 0.0
var _pl_face := 0
var _pl_target := Vector2.ZERO   # world px
var _pl_t0 := 0


func _pl_handle(id: int) -> Vector2:
	for h in battle.overlay.place_handles:
		if int(h["id"]) == id:
			return _world_to_screen(h["pos"])
	return Vector2(-1, -1)


## A viewport point at least 110 px from every handle of the ghost, clear of the HUD and of the toolbar.
func _pl_free_spot() -> Vector2:
	var vr := battle.get_viewport_rect()
	for y in range(130, int(vr.size.y) - 200, 40):
		for x in range(120, int(vr.size.x) - 120, 60):
			var sp := Vector2(x, y)
			if battle.hud.is_over_ui(sp):
				continue
			var ok := true
			for h in battle.overlay.place_handles:
				if battle.world_to_screen(h["pos"]).distance_to(sp) < 110.0:
					ok = false
			if battle.hud.place_bar.visible and battle.hud.place_bar.get_global_rect().grow(40.0).has_point(sp):
				ok = false
			if ok:
				return sp
	return Vector2(300, 250)


func _pl_pending() -> int:
	return battle.orders.pending_count()


func _step_pl_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	ConfirmOrders.force = "on"
	battle = Battle.new()
	battle.scenario_id = "skirmish"
	battle.seed_value = 7
	root.add_child(battle)


func _step_pl_select() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	_pl_u = u_inf
	_pl_u2 = u_pike
	for u in sim.n_units:
		if sim.u_side[u] == 0 and sim.u_type[u] == UT.HEAVY:
			_pl_u = u
			break
	for u in sim.n_units:
		if sim.u_side[u] == 0 and sim.u_type[u] == UT.PIKE:
			_pl_u2 = u
			break
	battle._select(_pl_u)
	_focus(sim.u_ax[_pl_u], sim.u_ay[_pl_u] - 30 * 1024)
	_check(battle._confirm_on(), "placement: Confirm orders on, units selected, the battle running")
	_pl_orders = _pl_pending()


func _step_pl_tap() -> void:
	_no_double_tap()
	var sim := battle.sim
	_pl_target = Vector2(sim.u_ax[_pl_u], sim.u_ay[_pl_u] - 30 * 1024) / 1024.0 * Battle.PX_PER_M
	var p := _world_to_screen(_pl_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_tap() -> void:
	var b := battle
	_check(b.place_on and b.place_kind == "line", "placement: a tap on the ground places a ghost (%s)" % b.place_kind)
	_check(_pl_pending() == _pl_orders, "placement: ... and orders nothing (%d pending)" % (_pl_pending() - _pl_orders))
	_check(b.place_c.distance_to(_pl_target) < 6.0, "placement: ... at the tap")
	_check(b.selection.size() == 1 and b.hud.place_bar.visible, "placement: ... the selection stays and the toolbar shows")
	_check(b.overlay.place_on and b.overlay.place_handles.size() == 4, "placement: a line ghost has body, front and two end handles (%d)" % b.overlay.place_handles.size())
	var sim := b.sim
	_check(b.place_exact and b.place_len > 0.0 and absi(int((b._place_layout[0] as Dictionary)["files"]) - b.orders.value(_pl_u, "files")) == 0,
		"placement: the ghost keeps the unit's own frontage")
	_pl_c0 = b.place_c
	_pl_len0 = b.place_len
	_check(sim.phase == BattleSim.PHASE_BATTLE, "placement: in the battle phase")


func _step_pl_body_down() -> void:
	var p := _pl_handle(Overlay.PH_BODY)
	_touch(0, p, true)
	_drag(0, p + Vector2(30, 0), Vector2(30, 0))
	_drag(0, p + Vector2(60, 0), Vector2(30, 0))


func _step_pl_body_up() -> void:
	_touch(0, _pl_handle(Overlay.PH_BODY), false)


func _step_pl_check_body() -> void:
	var b := battle
	var pr := BoardView.dir_world(Vector2(1, 0)).normalized()   # (the drag is screen-right: along dir_world, not world east at a turned yaw)
	var pmove := b.place_c - _pl_c0
	_check(b.place_on and pmove.dot(pr) > 10.0 and absf(pmove.cross(pr)) < 30.0, "placement: the body handle moves the ghost (along the drag %.0f, across %.0f)" % [pmove.dot(pr), pmove.cross(pr)])
	_check(_pl_pending() == _pl_orders and b.selection.size() == 1, "placement: ... without an order")
	_check(b.camera.position.is_finite(), "placement: the camera did not pan with the drag")


func _step_pl_front_down() -> void:
	var b := battle
	_pl_c0 = b.place_c
	var p := _pl_handle(Overlay.PH_FRONT)
	_touch(0, p, true)
	var tgt := _world_to_screen(b.place_c + Vector2.from_angle(deg_to_rad(45.0)) * 220.0)
	_drag(0, (p + tgt) * 0.5, Vector2.ZERO)
	_drag(0, tgt, Vector2.ZERO)


func _step_pl_front_up() -> void:
	_touch(0, _world_to_screen(battle.place_c + Vector2.from_angle(deg_to_rad(45.0)) * 220.0), false)


func _step_pl_check_front() -> void:
	var b := battle
	var d := absi(((b.place_face - 128 + 512) & 1023) - 512)
	_check(d <= 2, "placement: the front handle turns the ghost, snapped to 15 degrees (face %d, want 128)" % b.place_face)
	_check(b.place_c.distance_to(_pl_c0) < 2.0 and _pl_pending() == _pl_orders, "placement: ... in place, no order")
	_check(b.overlay.place_face == b.place_face, "placement: the overlay draws the new facing")


func _step_pl_end_down() -> void:
	var b := battle
	_pl_len0 = b.place_len
	var ang := b.place_face * TAU / 1024.0
	var right := Vector2(-sin(ang), cos(ang))
	var p := _pl_handle(Overlay.PH_END_B)
	_touch(0, p, true)
	var tgt := _world_to_screen(b.place_c + right * (b.place_len * 0.5 + 60.0))
	_drag(0, (p + tgt) * 0.5, Vector2.ZERO)
	_drag(0, tgt, Vector2.ZERO)
	_pl_target = b.place_c + right * (b.place_len * 0.5 + 60.0)


func _step_pl_end_up() -> void:
	_touch(0, _world_to_screen(_pl_target), false)


func _step_pl_check_end() -> void:
	var b := battle
	_check(b.place_len > _pl_len0 + 10.0 and not b.place_exact, "placement: an end handle widens the line (%.0f -> %.0f px)" % [_pl_len0, b.place_len])
	_check(b.place_len <= b.overlay.max_line_px() + 1.0, "placement: ... one rank long at most")
	_check(_pl_pending() == _pl_orders, "placement: ... no order yet")


func _step_pl_retap() -> void:
	_no_double_tap()
	var spot := _pl_free_spot()   # (clear of every handle of the ghost and of the HUD)
	_pl_target = battle._screen_to_world(spot)
	var p := _vp_to_window(spot)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_retap() -> void:
	var b := battle
	_check(b.place_on and b.place_c.distance_to(_pl_target) < 6.0 and _pl_pending() == _pl_orders, "placement: a tap elsewhere places the ghost again, no order")
	_check(b.place_exact, "placement: ... a fresh ghost keeps the frontage again")


func _step_pl_run() -> void:
	_tap_control(battle.hud.place_run)


func _step_pl_go() -> void:
	_check(battle.place_run and battle.hud.place_run.button_pressed, "placement: the Run toggle lights")
	_pl_face = battle.place_face
	_pl_orders = _pl_pending()
	_tap_control(battle.hud.place_go)


func _step_pl_check_go() -> void:
	var b := battle
	_check(_pl_pending() == _pl_orders + 1, "placement: Go sends exactly one order (%d)" % (_pl_pending() - _pl_orders))
	_check(b.orders.value(_pl_u, "order") == BattleSim.O_MOVE and b.orders.value(_pl_u, "run") == 1, "placement: ... a move, running")
	_check(b.orders.value(_pl_u, "dface") == _pl_face, "placement: ... facing as the ghost (%d / %d)" % [b.orders.value(_pl_u, "dface"), _pl_face])
	_check(b.selection.is_empty() and not b.place_on and not b.hud.place_bar.visible, "placement: ... the selection clears and the ghost goes")
	_check(b.hud.undo_toast.visible and b.hud.undo_button.visible and b.hud.undo_toast_label.text.contains(": "), "placement: the Undo toast names the order (\"%s\")" % b.hud.undo_toast_label.text)
	_check(b.hud.undo_toast.get_global_rect().end.y <= b.hud._bottom.get_global_rect().position.y + 1.0, "placement: the toast sits above the card bar")
	_pl_target = Vector2(b.orders.value(_pl_u, "dx"), b.orders.value(_pl_u, "dy"))


func _step_pl_undo() -> void:
	_tap_control(battle.hud.undo_button)


func _step_pl_check_undo() -> void:
	var b := battle
	_check(b._undo_stack.is_empty() and not b.hud.undo_toast.visible, "placement: the toast's Undo takes the order back and hides")
	_check(b.orders.value(_pl_u, "order") != BattleSim.O_MOVE or Vector2(b.orders.value(_pl_u, "dx"), b.orders.value(_pl_u, "dy")) != _pl_target,
		"placement: ... the unit's destination is restored")


func _step_pl_x_setup() -> void:
	_no_double_tap()
	_tap_control(battle.hud._cards[_pl_u])


func _step_pl_x() -> void:
	_no_double_tap()
	_check(battle.selection == [_pl_u], "placement: tapping a card reselects")
	_pl_orders = _pl_pending()
	var sim := battle.sim
	var p := _world_to_screen(Vector2(sim.u_ax[_pl_u], sim.u_ay[_pl_u] - 30 * 1024) / 1024.0 * Battle.PX_PER_M)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_x() -> void:
	_check(battle.place_on, "placement: a ghost again after reselecting")
	_tap_control(battle.hud.place_x)


func _step_pl_drag_down() -> void:
	var b := battle
	_check(not b.place_on and b.selection.size() == 1 and _pl_pending() == _pl_orders, "placement: X drops the ghost, nothing ordered, the selection stays")
	_no_double_tap()
	var sim := b.sim
	var a := Vector2(sim.u_ax[_pl_u] - 25 * 1024, sim.u_ay[_pl_u] - 35 * 1024) / 1024.0 * Battle.PX_PER_M
	var c := a + Vector2(25, 0) * Battle.PX_PER_M
	_pl_target = c
	var pa := _world_to_screen(a)
	_touch(0, pa, true)
	var pc := _world_to_screen(c)
	_drag(0, (pa + pc) * 0.5, Vector2.ZERO)
	_drag(0, pc, Vector2.ZERO)
	_pl_c0 = (a + c) * 0.5


func _step_pl_drag_up() -> void:
	_touch(0, _world_to_screen(_pl_target), false)


func _step_pl_check_drag() -> void:
	var b := battle
	_check(b.place_on and b.place_kind == "line" and not b.place_exact and _pl_pending() == _pl_orders, "placement: a line drag places a line ghost, no order")
	_check(b.place_c.distance_to(_pl_c0) < 8.0 and absf(b.place_len - 25.0 * Battle.PX_PER_M) < 12.0, "placement: ... along the drag (%.0f px long)" % b.place_len)
	_check(b.place_face == 768, "placement: ... left to right faces up (%d)" % b.place_face)


func _step_pl_enemy() -> void:
	_no_double_tap()
	_pl_orders = _pl_pending()
	var p := battle.marker_screen(u_enemy)
	var pw := _vp_to_window(p)
	_touch(0, pw, true)
	_touch(0, pw, false)


func _step_pl_check_enemy() -> void:
	var b := battle
	_check(_pl_pending() == _pl_orders + 1 and b.orders.value(_pl_u, "order") == BattleSim.O_ATTACK, "placement: a tap on an enemy attacks at once (%d)" % (_pl_pending() - _pl_orders))
	_check(b.selection.size() == 1, "placement: ... and the selection stays after a direct attack")
	_check(not b.place_on, "placement: ... the ghost is dropped")


func _step_pl_double_a() -> void:
	_no_double_tap()
	_pl_orders = _pl_pending()
	var sim := battle.sim
	_pl_target = Vector2(sim.u_ax[_pl_u] + 10 * 1024, sim.u_ay[_pl_u] - 25 * 1024) / 1024.0 * Battle.PX_PER_M
	var p := _world_to_screen(_pl_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_double_b() -> void:
	var p := _world_to_screen(_pl_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_double() -> void:
	var b := battle
	_check(b.place_on and b.place_run and b.hud.place_run.button_pressed and _pl_pending() == _pl_orders, "placement: a double tap lights the ghost's Run and orders nothing")
	b._place_clear()


func _step_pl_pinch() -> void:
	var b := battle
	_no_double_tap()
	_pl_orders = _pl_pending()
	var c := _vp_to_window(Vector2(600, 300))
	_touch(0, c - Vector2(40, 0), true)
	_touch(1, c + Vector2(40, 0), true)
	_drag(0, c - Vector2(60, 0), Vector2(-20, 0))
	_drag(1, c + Vector2(60, 0), Vector2(20, 0))
	_touch(0, c - Vector2(60, 0), false)
	_touch(1, c + Vector2(60, 0), false)
	# A finger down at once after the pinch (the thumb that was still on the glass).
	b._last_tap_time = -10.0
	var p := _world_to_screen(_pl_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_pinch() -> void:
	_check(not battle.place_on and _pl_pending() == _pl_orders, "guard: a tap within 300 ms after a pinch is dropped")
	_check(int(battle._input_counts.get("tap_after_gesture_dropped", 0)) >= 1, "guard: ... and counted")
	_pl_t0 = Time.get_ticks_msec()


func _step_pl_after_wait() -> void:
	if Time.get_ticks_msec() - _pl_t0 < 450:
		steps.push_front(_step_pl_after_wait)
		return
	_no_double_tap()
	battle._multi_end_ms = -100000   # (the pinch is long over)
	var p := _world_to_screen(_pl_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_after() -> void:
	_check(battle.place_on, "guard: a tap 450 ms after the pinch places the ghost")
	battle._place_clear()


func _step_pl_wp_a() -> void:
	_no_double_tap()
	battle._select(_pl_u2)
	_pl_orders = _pl_pending()
	var sim := battle.sim
	_pl_target = Vector2(sim.u_ax[_pl_u2], sim.u_ay[_pl_u2] - 30 * 1024) / 1024.0 * Battle.PX_PER_M
	_focus(sim.u_ax[_pl_u2], sim.u_ay[_pl_u2] - 30 * 1024)
	var p := _world_to_screen(_pl_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_wp_b() -> void:
	_check(battle.place_on, "waypoint: a ghost to start from")
	_tap_control(battle.hud.place_wp)


func _step_pl_check_wp() -> void:
	var b := battle
	_check(_pl_pending() == _pl_orders + 1 and b.waypoint_mode and b.selection.size() == 1 and not b.place_on,
		"waypoint: the toolbar's Waypoint orders the ghost as a stop, keeps the selection and the tool (%d orders)" % (_pl_pending() - _pl_orders))
	_check(not b.hud.place_bar.visible, "waypoint: ... the toolbar waits for the next ghost")
	b._select(-1)
	_check(not b.waypoint_mode, "waypoint: deselecting ends it")


func _step_pl_group() -> void:
	_no_double_tap()
	var b := battle
	b._select(_pl_u)
	b._toggle_in_selection(_pl_u2)
	_pl_orders = _pl_pending()
	var sim := b.sim
	_focus(sim.u_ax[_pl_u], sim.u_ay[_pl_u] - 30 * 1024)
	_pl_target = Vector2(sim.u_ax[_pl_u], sim.u_ay[_pl_u] - 30 * 1024) / 1024.0 * Battle.PX_PER_M
	var p := _world_to_screen(_pl_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_group() -> void:
	var b := battle
	_check(b.place_on and b.place_kind == "group" and b.overlay.place_handles.size() == 2 and b._place_layout.size() == 2,
		"placement: a tap with two units places the group's shape (%s, %d handles)" % [b.place_kind, b.overlay.place_handles.size()])
	_check(_pl_pending() == _pl_orders, "placement: ... no order")
	_tap_control(b.hud.place_go)
	_pl_orders += 0


func _step_pl_two_finger() -> void:
	var b := battle
	_check(_pl_pending() == _pl_orders + 2 and b.selection.is_empty(), "placement: Go on a group sends one order a unit (%d) and clears" % (_pl_pending() - _pl_orders))
	_check(b.hud.undo_toast_label.text.begins_with("2 units: "), "placement: ... the toast says \"%s\"" % b.hud.undo_toast_label.text)
	_no_double_tap()
	b._select(_pl_u)
	_pl_orders = _pl_pending()
	var sim := b.sim
	_pl_target = Vector2(sim.u_ax[_pl_u], sim.u_ay[_pl_u] - 30 * 1024) / 1024.0 * Battle.PX_PER_M
	var p := _world_to_screen(_pl_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_two_finger() -> void:
	_check(battle.place_on, "placement: a ghost before the two-finger tap")
	_step_two_tap()


func _step_pl_off_quick() -> void:
	var b := battle
	_check(not b.place_on and b.selection.is_empty(), "placement: a two-finger tap drops the ghost and deselects")
	ConfirmOrders.force = "off"
	b._select(_pl_u)
	b.sim.u_fighting[_pl_u] = 5
	_no_double_tap()
	_pl_orders = _pl_pending()
	var p := _world_to_screen(_pl_target)
	b._multi_end_ms = -100000
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pl_check_off_quick() -> void:
	var b := battle
	_check(_pl_pending() == _pl_orders and not b.place_on, "guard: Confirm off, a quick tap that orders a fighting unit is held back")
	_check(b._hold_hint_done, "guard: ... with the hint \"Hold to order a fighting unit\"")
	_no_double_tap()
	b._multi_end_ms = -100000


func _step_pl_off_hold_down() -> void:
	_pl_t0 = Time.get_ticks_msec()
	_touch(0, _world_to_screen(_pl_target), true)


func _step_pl_off_hold_wait() -> void:
	if Time.get_ticks_msec() - _pl_t0 < 320:
		steps.push_front(_step_pl_off_hold_wait)


func _step_pl_off_hold_up() -> void:
	_touch(0, _world_to_screen(_pl_target), false)


func _step_pl_check_off_hold() -> void:
	var b := battle
	_check(_pl_pending() == _pl_orders + 1 and b.orders.value(_pl_u, "order") == BattleSim.O_MOVE, "guard: ... a held tap (0.25 s) orders it (%d)" % (_pl_pending() - _pl_orders))
	_check(b.selection.size() == 1, "guard: Confirm off keeps today's rule: the selection stays after the order")
	b.sim.u_fighting[_pl_u] = 0
	ConfirmOrders.force = "off"


# ----------------------------- the placement tool in the deployment ---

var _pd_u := -1
var _pd_target := Vector2.ZERO


func _step_pd_start() -> void:
	if is_instance_valid(battle):
		battle.queue_free()
	ConfirmOrders.force = "on"
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 300, "height_m": 300, "ai_sides": [1], "orders": [], "units": [
		Scenarios.unit(0, UT.HEAVY, 100, 150, 270, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.HEAVY, 100, 150, 60, Scenarios.FACE_DOWN)],
		"terrain": {"kind": 0}, "deploy_time": 600}
	battle.seed_value = 7
	root.add_child(battle)


func _step_pd_tap_in() -> void:
	_no_double_tap()
	var sim := battle.sim
	for u in sim.n_units:
		if sim.u_side[u] == 0:
			_pd_u = u
	battle._select(_pd_u)
	_focus(150 * 1024, 240 * 1024)
	_pd_target = Vector2(110.0, 240.0) * Battle.PX_PER_M
	var p := _world_to_screen(_pd_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pd_check_in() -> void:
	var b := battle
	var sim := b.sim
	_check(sim.phase == BattleSim.PHASE_DEPLOY and b._confirm_on(), "deployment placement: Confirm on in the deployment phase")
	_check(b.place_on and b.hud.place_bar.visible, "deployment placement: a tap on the ground in the zone shows the ghost and the toolbar")
	_check(b.place_c.distance_to(_pd_target) < 6.0, "deployment placement: ... at the tap")
	_check(b.hud.place_wp.disabled and b.hud.place_run.disabled, "deployment placement: ... Waypoint and Run are off (no march yet)")
	_check(sim.u_ax[_pd_u] == 150 * 1024, "deployment placement: ... the unit has not moved yet (ax %d)" % sim.u_ax[_pd_u])


var _pd_tries := 0


## The placement is an order for the next tick: step the sim (it may be paused) until nothing is pending.
func _step_pd_settle() -> void:
	if battle.paused:
		battle._toggle_pause()
	if battle.sim.pending_orders.size() > 0 and _pd_tries < 200:
		_pd_tries += 1
		steps.push_front(_step_pd_settle)
		return
	_pd_tries = 0


func _step_pd_go() -> void:
	_tap_control(battle.hud.place_go)


func _step_pd_check_go() -> void:
	var b := battle
	var sim := b.sim
	_check(not b.place_on and b.selection.is_empty() and not b.hud.place_bar.visible, "deployment placement: Go clears the ghost and the selection")
	_check(absf(float(sim.u_ax[_pd_u]) / 1024.0 - 110.0) < 4.0 and absf(float(sim.u_ay[_pd_u]) / 1024.0 - 240.0) < 12.0,
		"deployment placement: ... and the unit stands at the ghost (%.1f, %.1f)" % [sim.u_ax[_pd_u] / 1024.0, sim.u_ay[_pd_u] / 1024.0])
	_check(sim.phase == BattleSim.PHASE_DEPLOY, "deployment placement: ... still deploying")


func _step_pd_tap_out() -> void:
	_no_double_tap()
	battle._select(_pd_u)
	_focus(150 * 1024, 150 * 1024)
	_pd_target = Vector2(150.0, 120.0) * Battle.PX_PER_M   # (the enemy's half: outside our zone)
	var p := _world_to_screen(_pd_target)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_pd_check_out() -> void:
	var b := battle
	var sim := b.sim
	_check(b.place_on and not b._place_layout.is_empty(), "deployment placement: a tap outside the zone still shows the ghost")
	var c: Vector2 = (b._place_layout[0] as Dictionary)["centre"] / Battle.PX_PER_M * 1024.0
	var zp := BattleSim.deploy_clamp(sim, 0, int(c.x), int(c.y))
	_check(zp.z == 1 and absi(zp.x - int(c.x)) <= 1 and absi(zp.y - int(c.y)) <= 1 and c.y > 120.0 * 1024.0 + 1024.0,
		"deployment placement: ... its footprint is held inside the zone (y %.0f m)" % (c.y / 1024.0))


func _step_pd_go_out() -> void:
	_tap_control(battle.hud.place_go)


func _step_pd_check_go_out() -> void:
	var sim := battle.sim
	var zp := BattleSim.deploy_clamp(sim, 0, sim.u_ax[_pd_u], sim.u_ay[_pd_u])
	_check(zp.x == sim.u_ax[_pd_u] and zp.y == sim.u_ay[_pd_u] and sim.u_ay[_pd_u] > 120 * 1024,
		"deployment placement: Go outside the zone puts the unit in the zone's edge (y %.0f m)" % (sim.u_ay[_pd_u] / 1024.0))
	ConfirmOrders.force = "off"


# ----------------------------- attack as the last waypoint ---

var _wa_ok := false
var _wa_pending := 0


func _step_wa_start() -> void:
	_wa_ok = (BattleSim as GDScript).get_script_constant_map().has("WP_ATTACK")
	if not _wa_ok:
		print("SKIP waypoint attack: the sim has no WP_ATTACK yet")
		return
	ConfirmOrders.force = "off"
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.scenario_id = "skirmish"
	battle.seed_value = 7
	root.add_child(battle)


func _step_wa_tap_ground() -> void:
	if not _wa_ok:
		return
	if not battle.paused:
		battle._toggle_pause()
	var sim := battle.sim
	battle._select(u_inf)
	battle.hud.waypoints_button.pressed.emit()
	_focus(sim.u_ax[u_inf], sim.u_ay[u_inf] - 30 * 1024)
	_no_double_tap()
	var p := _world_to_screen(Vector2(sim.u_ax[u_inf], sim.u_ay[u_inf] - 30 * 1024) / 1024.0 * Battle.PX_PER_M)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_wa_tap_enemy() -> void:
	if not _wa_ok:
		return
	_wa_pending = battle.orders.pending_count()
	_no_double_tap()
	var p := _vp_to_window(battle.marker_screen(u_enemy))
	_touch(0, p, true)
	_touch(0, p, false)


func _step_wa_check() -> void:
	if not _wa_ok:
		return
	var b := battle
	var ch: Array = b.orders.chain(u_inf)
	_check(b.orders.pending_count() == _wa_pending + 1 and not ch.is_empty() and int((ch.back() as Dictionary)["attack"]) >= 0,
		"waypoint attack: a tap on an enemy in the waypoints tool adds the attack as the last point (%d orders)" % (b.orders.pending_count() - _wa_pending))
	_check(b.waypoint_mode and b.selection.size() == 1, "waypoint attack: the tool stays on")
	_wa_pending = b.orders.pending_count()


func _step_wa_remove() -> void:
	if not _wa_ok:
		return
	_no_double_tap()
	var ch: Array = battle.orders.chain(u_inf)
	if ch.is_empty():
		return
	var at: Vector2i = (ch.back() as Dictionary)["at"]
	var p := _world_to_screen(Vector2(at) / 1024.0 * Battle.PX_PER_M)
	_touch(0, p, true)
	_touch(0, p, false)


func _step_wa_check_removed() -> void:
	if not _wa_ok:
		return
	var ch: Array = battle.orders.chain(u_inf)
	_check(ch.is_empty() or not int((ch.back() as Dictionary)["attack"]) >= 0, "waypoint attack: a tap on the swords dot takes it out")


# ----------------------------- the backquote key for Waypoints; the Orders overlay's chains ---

func _step_wk_key() -> void:
	if not _wa_ok:
		return
	var b := battle
	_check(b.waypoint_mode and b.hud.waypoints_button.button_pressed, "waypoints key: the tool is on, lit, before the key")
	_key(KEY_QUOTELEFT)
	_check(not b.waypoint_mode and not b.hud.waypoints_button.button_pressed, "waypoints key: the backquote key turns the tool off as the button does")
	_key(KEY_QUOTELEFT)
	_check(b.waypoint_mode and b.hud.waypoints_button.button_pressed, "waypoints key: the backquote key turns it on again, lit")
	_check(Controls.action_for_key(_wk_event(), "battle") == "waypoints" and Controls.key_text(Controls.binding("waypoints")) != "",
		"waypoints key: the controls table names the key for the help page (%s)" % Controls.key_text(Controls.binding("waypoints")))
	var p := _world_to_screen(Vector2(b.sim.u_ax[u_inf], b.sim.u_ay[u_inf] - 30 * 1024) / 1024.0 * Battle.PX_PER_M)
	_no_double_tap()
	_touch(0, p, true)
	_touch(0, p, false)


func _wk_event() -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = KEY_QUOTELEFT
	e.pressed = true
	return e


func _step_wk_tap_enemy() -> void:
	if not _wa_ok:
		return
	_no_double_tap()
	var p := _vp_to_window(battle.marker_screen(u_enemy))
	_touch(0, p, true)
	_touch(0, p, false)


func _step_wk_overlay() -> void:
	if not _wa_ok:
		return
	var b := battle
	var ch: Array = b.orders.chain(u_inf)
	_check(ch.size() >= 2 and int((ch.back() as Dictionary)["attack"]) >= 0, "orders overlay chains: set up, a stop and an attack on the chain (%d)" % ch.size())
	b._select(-1)
	if not b.overlay.show_all_orders:
		b._on_orders_toggled(true)
	_check(b.overlay.show_all_orders and b.selection.is_empty(), "orders overlay chains: overlay on, nothing selected")
	var list: Array = b.overlay.all_orders_chains()
	var hit: Dictionary = {}
	var n_mine := 0
	for c in list:
		if int(c["unit"]) == u_inf:
			hit = c
			n_mine += 1
		_check(b.sim.u_side[int(c["unit"])] == b.overlay.player_side, "orders overlay chains: only friendly units (unit %d)" % int(c["unit"]))
	_check(n_mine == 1 and not hit.is_empty() and bool(hit["ends_in_attack"]) and (hit["points"] as Array).size() == ch.size(),
		"orders overlay chains: the unit's chain is listed once, with its stops and the attack end (%d listed)" % n_mine)
	b._select(u_inf)
	n_mine = 0
	for c in b.overlay.all_orders_chains():
		if int(c["unit"]) == u_inf:
			n_mine += 1
	_check(n_mine == 0 and b.overlay.selected_units.has(u_inf), "orders overlay chains: with the unit selected the overlay does not list it again (_draw_selected draws it)")
	b._select(-1)
	b.overlay.queue_redraw()


func _step_wk_shot() -> void:
	if not _wa_ok:
		return
	var img := root.get_viewport().get_texture().get_image()
	if img != null:
		DirAccess.make_dir_recursive_absolute(OS.get_environment("HOME") + "/.cache/sc_wp/shots")
		img.save_png(OS.get_environment("HOME") + "/.cache/sc_wp/shots/orders_chain.png")
	battle._on_orders_toggled(false)


# ----------------------------- the caracole's phase on the card ---

func _step_car_start() -> void:
	ConfirmOrders.force = "off"
	if is_instance_valid(battle):
		battle.queue_free()
	battle = Battle.new()
	battle.scenario_id = "skirmish"
	battle.seed_value = 7
	root.add_child(battle)


func _step_car_check() -> void:
	var sim := battle.sim
	if not battle.paused:
		battle._toggle_pause()
	# (The skirmish has no pistoleers: the phase is set on the cavalry by hand; the card only reads it.)
	sim.car_on = 1
	for arr in [sim.u_car, sim.u_crk, sim.u_crt, sim.u_crv]:
		arr.resize(sim.n_units)
	var f: Object = battle.hud._faces[u_cav]
	var cases := [[0, ""], [1, "Firing"], [2, "Wheeling"], [3, "Reloading 20 s"]]
	for c in cases:
		sim.u_car[u_cav] = c[0]
		sim.u_crk[u_cav] = sim.tick - 100
		battle.hud.update_cards(sim)
		_check(f.state_text == c[1] and (c[0] == 0 or f.summary.contains(c[1])), "caracole: the card says \"%s\" in phase %d (\"%s\")" % [c[1], c[0], f.state_text])
	sim.u_car[u_cav] = 3
	sim.u_crk[u_cav] = sim.tick - 295
	battle.hud.update_cards(sim)
	_check(f.state_text == "Reloading 1 s", "caracole: the reload counts down (\"%s\")" % f.state_text)
	sim.u_car[u_cav] = 0
	battle.hud.update_cards(sim)
	battle.overlay.queue_redraw()
	battle._select(u_cav)


func _step_car_double_a() -> void:
	_no_double_tap()
	var p := _vp_to_window(battle.marker_screen(u_enemy))
	_touch(0, p, true)
	_touch(0, p, false)


func _step_car_double_b() -> void:
	var p := _vp_to_window(battle.marker_screen(u_enemy))
	_touch(0, p, true)
	_touch(0, p, false)


func _step_car_check_double() -> void:
	var n := 0
	var all_charge := true
	for o in battle.sim.pending_orders:
		if int(o["type"]) == BattleSim.ORDER_ATTACK and int(o["unit"]) == u_cav:
			n += 1
			if int(o.get("charge", 0)) != 1 and int(o.get("run", 0)) == 1:
				all_charge = false
	_check(n >= 1 and all_charge, "caracole: a double tap on the enemy sends the attack with the charge flag (%d orders)" % n)
