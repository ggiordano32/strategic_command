extends Node2D
## The real-time sea battle screen (N3a; docs/DESIGN.md "Sea battles (as
## built, N3a)"). View only: it runs sim/sea_sim.gd at 10 ticks a second
## (pause, 1x, 2x, 4x), draws it interpolated between ticks and turns taps
## into sim orders (solo: queued with the sim's own tick).
##
## Live co-op at sea (`coop`, game/net/coop_session.gd, as the land battle
## view does it): the session's lockstep runs the SeaSim (this view rebinds
## to it when it starts or restores a snapshot); orders go through
## coop.issue() for the ships this player commands only (a tap on a
## team-mate's ship says whose it is); II and the speeds are votes; Gift
## hands the selected ships to a team-mate (the picker when there are
## several); the card column marks whose each ship is; the co-op HUD
## (game/coop_hud.gd: the roster strip, the lobby, waiting / resync status,
## vote chips, Continue without a disconnected player) sits over it;
## Continue at the end waits for the final frame; coop_exit_result() is what
## the campaign screen uploads (the host once; the last player's forfeit).
##
## Touch first (phones and tablets; the mouse emulates touch): tap a ship
## of yours to select it (tap it again: only it; double-tap: the whole
## fleet), long-press and drag for a box; with ships selected tap the sea
## to sail there (a straight course, drawn; the wind changes her speed,
## not her course), tap an enemy to engage her (broadside on, focused fire) or,
## with Board armed, to lay alongside and board; one finger drags the view,
## two pinch to zoom (the wheel zooms too). Since 2026-11-13 the HUD is the
## land's (game/sea_hud.gd, docs/design/ui.md "The sea battle HUD in line with
## the land's"): the chips set the selected ships' sails (full / battle / heave
## to), shot (round / chain / grape), fire at will, board, hold course, flee; the
## card strip lists your ships (crew, hull, rigging, loaded broadsides, marks);
## the wind rose sits top left; on a touch screen a tap on the sea places a
## ghost and the Go bar.
##
## The 3D view (stage D1, `--sea-view=3d`, docs/design/sea.md "The sea battle in 3D, stage D1"): game/sea_view3d.gd draws the sea, the
## ships and the orders in a 3D room with a camera of its own in place of the layers below; the HUD, the input decisions and co-op are
## this script's either way.
##
## Drawn (2D): the sea with waves running before the wind, land and shoals from
## the sim's grid (smoothed), top-down hulls with gunports, sails that
## brace round with the wind and tear with the rigging, flags (white when
## struck), wakes, broadside smoke and muzzle flashes drifting downwind
## (the land battle's gun-smoke look), shot splashes and splinters, fires
## by their intensity, the magazine blast, sinking and wreckage, grapples.
##
## N3b deck melee: while ships are grappled an inset (top right; a tap
## centres the pair) shows the two decks side by side in the diorama look:
## planking, rails, masts, grapnel lines, the crews as little groups of men
## in their ship's colour (the captain gilded), cold-steel sparks, pistol and
## musket smoke, each side's men and heart; the clash and volleys play
## through the audio hooks; the outcome (taken / thrown back / both spent)
## stays a moment. N3c fire ships: a tarred hull with brushwood on deck;
## lit, she blazes from end to end under a black column, her crew pull away
## in the boat, and what she grapples catches; "Light her" in the bar, and
## a tap on an enemy sends her in.

signal exit_requested

const Quality := preload("res://game/quality.gd")
const RenderScale := preload("res://game/render_scale.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
const BTheme := preload("res://game/battle_theme.gd")
const SeaKey := preload("res://game/sea_key.gd")
const CData := preload("res://campaign/cdata.gd")
const AudioFx := preload("res://game/audio.gd")
const CoopHud := preload("res://game/coop_hud.gd")
const SeaBook := preload("res://game/sea_book.gd")
const Lockstep := preload("res://sim/lockstep.gd")
const SeaView3D := preload("res://game/sea_view3d.gd")
const Controls := preload("res://game/controls.gd")
const SeaHud := preload("res://game/sea_hud.gd")
const SeaMarks := preload("res://game/sea_marks.gd")
const StatusMarks := preload("res://game/status_marks.gd")
const BattleMenu := preload("res://game/battle_menu.gd")
const UiScale := preload("res://game/ui_scale.gd")
const BrassRule := preload("res://game/brass_rule.gd")

const TICK_SEC := 0.1
const MAX_STEPS := 4
const ZOOM_MIN := 0.12
const ZOOM_MAX := 3.0
const DRAG_PX := 16.0
const LONG_PRESS := 0.35
const V3_TWIST_DEAD := 0.14       # radians (8 degrees) of two-finger twist before it turns the table (3D view)
const V3_KEY_TURN := 1.4          # radians a second (Q / E held)
const V3_KEY_TILT := 30.0         # degrees a second (Home / End held)
const DOUBLE_TAP := 0.35
const GunSmoke := preload("res://game/gun_smoke.gd")
const BattleLook := preload("res://game/battle_look.gd")
const SeaLook := preload("res://game/sea_look.gd")
const COL_SEA := Color(0.13, 0.36, 0.5)
const COL_SEA_DEEP := Color(0.09, 0.27, 0.4)
const COL_SAIL := Color(0.96, 0.94, 0.86)
const COL_HULL := Color(0.42, 0.27, 0.16)
const COL_DECK := Color(0.68, 0.55, 0.37)
const SIDE_COLS := [Color(0.25, 0.55, 0.95), Color(0.9, 0.3, 0.25)]
const SPEEDS := [0, 4, 8, 16]   # quarter steps: pause, 1x, 2x, 4x
const VIS := 1.5                 # ships drawn this much larger than their length (to read on a phone)

# ---- set by whoever opens it ----
var scenario: Dictionary = {}
var seed_value := 1
var player_side := 0
var campaign_mode := false
var title_text := "Sea battle"
var side_names := ["Your fleet", "The enemy"]
var side_cols: Array = SIDE_COLS.duplicate()
var coop = null              # live co-op: game/net/coop_session.gd (null: solo)
var coop_hud = null
var coop_region := ""
var look_cell := Vector2i(-1, -1)   # the campaign cell of the battle (the look: bathymetry, harbour fort); (-1, -1): none
var look_region := -1               # ... and its nearest region
var _look: SeaLook
var interactive := true
## The 3D view (game/sea_view3d.gd; stage D1 of the sea battle in 3D): set before the screen is added, or the default (D4; `--sea-view=2d` / the web's
## `?sea-view=2d` force the flat one); the 2D layers and Camera2D are then not built (`camera` is null) and `v3` is the world and its camera.
var view_3d := false
## Stage D4: the 3D view is the default everywhere; `force_2d` (or `--sea-view=2d`, the web's `?sea-view=2d`) keeps the flat screen as a developer aid.
var force_2d := false
var v3: SeaView3D = null
var _marks: Control = null         # (3D) the health bars over the ships and the selection box, drawn on the HUD from projected points
var _map_btn: Button = null
var _follow_btn: Button = null
var _turning := false
var _twist_acc := 0.0
var _twist_on := false
var _twist_prev := 1e9
var _c3 := Vector2(-1e9, -1e9)
var _rmb := false

var sim: SeaSim
var speed_q := 4
var _acc := 0.0
var _clock := 0.0
var _px := PackedFloat32Array()   # positions and headings before the last step (interpolation)
var _py := PackedFloat32Array()
var _ph := PackedFloat32Array()
var _wake: Array = []              # per ship: PackedVector2Array of recent positions
var _wake_t := 0.0
var selection: Array[int] = []
var arm := ""                      # "board": the next enemy tapped is boarded
var _ev_seen := 0
var _decided_at := -1.0
var _end_shown := false

# effects (view only)
var _gs := GunSmoke.new()  # broadside banks and haze (game/gun_smoke.gd), cap 420
var _fx: Array = []                # [kind, pos, age, a, b]: "splash", "hit", "flash", "blast", "shot", "debris"
var _msgs: Array = []              # [text, age, color]

# nodes
var camera: Camera2D
var _water: Node2D
var _land: Node2D
var _props: Node2D
var _ships: Node2D
var _sky: Node2D
var _hud: CanvasLayer
var hud: SeaHud                    # the land HUD over the sea (game/sea_hud.gd)
var menu = null                    # the land's Menu (game/battle_menu.gd)
var _menu_resume := -1             # solo: the speed to go back to when the menu / Keys page closes
var _speed_back := 4               # the speed Pause goes back to
var _info: Label
var _msg_lbl: Label
var _rose: Control
var _key_panel: PanelContainer = null
var _end_panel: PanelContainer
var marks := SeaMarks.new()        # the status marks (game/sea_marks.gd)
var _plate: PanelContainer = null  # the mark plate (hover / long press)
var _plate_ship := -1
var _plate_bar: Array = []         # a card's bar the plate explains: [ship, kind, side, Rect2 on the screen] (empty: the marks')
var _bh_cand: Array = []           # desktop hover on a card's bar
var _bh_since := 0.0
var _plate_until := 0.0
var _mh_cand := -1                 # desktop hover on a mark row
var _mh_since := 0.0
var _groups := {}                  # control groups: n (1..9) -> Array[int] of ships (view state of this peer)
var _grp_last := -1
var _grp_last_t := -10.0
var _undo_stack: Array = []        # batches: {"label": String, "ships": {ship: snapshot}}
var _ghost_on := false             # the Go bar: a ghost of the ships at the tapped place (touch)
var _ghost_pt := Vector2.ZERO      # ... that place, metres
var _ghost_ships: Array[int] = []
var test_touch := false            # testing aid: orders go through the Go bar as on a touch screen
var _rmb_pos := Vector2.ZERO
var _rmb_moved := false
var _inset: Control                # the deck melee inset (N3b)
var _inset_m := -1                 # the boarder (melee slot) shown
var _inset_end := ""               # the outcome shown after it ends
var _inset_end_t := -10.0
var _inset_t := -1                 # the target of the melee shown
var _dk_pos := {}                  # figure -> Vector2 drawn (cells, eased toward the sim's)
var _dk_smoke: Array = []          # [cell pos, age, size]
var _clash_t := 0.0

# input
var _touch := {}
var _press_pos := Vector2.ZERO
var _press_t := 0.0
var _dragging := false
var _boxing := false
var _box_a := Vector2.ZERO
var _box_b := Vector2.ZERO
var _pinch_d := 0.0
var _last_tap_t := -10.0
var _last_tap_ship := -1
# multi-select (2026-11-10): the set is `selection` (the first is the focus), add mode is the touch way to add and remove
const LONG_ADD := 0.48             # a long press on a ship enters add mode
const FORM_ABREAST_M := 70.0       # the formations' spacing, metres
const FORM_AHEAD_M := 90.0
const FORMS := [["Line abreast", "sea_form_abreast", "abreast"], ["Line ahead", "sea_form_ahead", "ahead"], ["As they are", "sea_form_asis", "asis"]]
## (2026-11-12) The deployment (sim PH_DEPLOY; docs/design/sea.md "Ship collisions and the sea deployment"): the bar's
## formations, applied to the selected ships (or the whole fleet) at once, each ship one O_PLACE.
const DEP_FORMS := [["Two lines", "sea_dep_lines", "lines"], ["Line abreast", "sea_dep_abreast", "abreast"], ["Line ahead", "sea_dep_ahead", "ahead"]]
var dep_form := "lines"
var _dep_panel: PanelContainer = null
var _dep_label: Label = null
var _dep_ready_btn: Button = null
var _dep_drag := -1                # the ship a press began on while deploying (a drag moves her, and the set she is in)
var _dep_dragging := false
var _dep_to := Vector2.ZERO        # the drag's point on the sea (metres)
var _dep_was := false              # the deployment was showing (the bar is rebuilt when it ends)
var form_uncross := true           # Line abreast swaps places so no two courses cross (a testing aid turns it off for the before picture)
var show_orders := false           # the Orders overlay (2026-11-26): every ship's course, target and place drawn bright, with its label
var _form_rec := {}                # ship -> {"kind", "rank", "n", "x", "y"}: the formation the last sail order gave her (view only; the label's "2/6")
var add_mode := false              # taps add or remove ships (the capsule's Done ends it)
var formation := "abreast"         # a tap on the sea with several ships selected: abreast / ahead / asis (remembered for the battle)
var test_shift := false            # testing aids: Shift / Ctrl count as held
var test_ctrl := false
var _press_shift := false          # Shift was held when this press began (a drag from it is the box)
var _lp_fired := false             # the long press on a ship fired: the release is not a tap
var _last_card := -1
var _last_card_t := -10.0
var _calpha := 1.0                 # co-op: interpolation between the last two ticks
var _cont_btn: Button = null
# order help (tooltips, the long-press card, the hint line) and the Ship book
var book: SeaBook = null
var _book_resume := -1             # solo: the speed to go back to when the book closes
var _hint_lbl: Label = null
var _hint_t := 0.0
var _pct_shown := {}               # sail setting -> clock when its speed % first showed in the status line
var _bar_fire := 0                 # (Douse) the selection's burning / dousing bits the chips were set for
var input_counts := {}             # telemetry counters of this battle's inputs ("douse")
const LONG_HELP := 0.5
const HINT_SEC := 3.0
const PCT_SEC := 6.0


func _ready() -> void:
	_gs.cap = 420
	sim = SeaSim.new()
	sim.setup(scenario, seed_value)
	var n := sim.n_units
	_px.resize(n)
	_py.resize(n)
	_ph.resize(n)
	for s in n:
		_wake.append(PackedVector2Array())
	_snap_prev()
	_look = SeaLook.new()
	_look.setup(sim, seed_value, scenario, look_cell, look_region)
	if (view_3d or wants_3d()) and not force_2d:
		view_3d = true
		v3 = SeaView3D.new()
		add_child(v3)
		v3.setup(self)
		RenderScale.apply(get_viewport())
		if RenderScale.want_governor():
			_rs_gov = RenderScale.Governor.new(RenderScale.session)
	else:
		_water = Node2D.new()
		_water.draw.connect(_draw_water)
		_water.material = _look.water_mat
		add_child(_water)
		_land = Node2D.new()
		_land.draw.connect(_draw_land)
		_land.material = _look.land_mat
		add_child(_land)
		_props = Node2D.new()
		_props.draw.connect(_look.draw_props.bind(_props))
		add_child(_props)
		_ships = Node2D.new()
		_ships.draw.connect(_draw_ships)
		add_child(_ships)
		_sky = Node2D.new()
		_sky.draw.connect(_draw_sky)
		add_child(_sky)
		camera = Camera2D.new()
		add_child(camera)
		camera.make_current()
	_frame_fleet()
	_build_hud()
	AudioFx.set_battle_kind("coast")
	AudioFx.enter_battle()
	for s in n:
		if sim.u_side[s] == player_side and _mine(s):
			selection.append(s)
			break
	if coop != null:
		_coop_ready()
	_refresh_bar()


## Auto 3D resolution (game/render_scale.gd), as the land battle's: measured once the Graphics check has decided, while the clock runs.
func _rs_step(delta: float) -> void:
	var live := _q_state >= 2 and speed_q != 0 and sim.ended == 0
	if coop != null and live:
		live = coop.ls.paused == 0
	var from := _rs_gov.scale
	var to := _rs_gov.tick(delta, live, not _rs_focus, RenderScale.real_pixels(get_window()))
	if to > 0:
		RenderScale.session = to
		RenderScale.apply(get_viewport())
		var undo := _rs_gov.why == "no_gain"
		print("render scale: %d%% -> %d%% (%.1f fps, %s)" % [from, to, _rs_gov.last_fps, _rs_gov.why])
		var d := {"from": from / 100.0, "to": to / 100.0, "fps": _rs_gov.last_fps, "why": _rs_gov.why}
		if undo:
			RenderScale.auto_off = true
			d["fps_before"] = _rs_gov.fps_before
		var tele := get_node_or_null("/root/Telemetry")
		if tele != null:
			tele.event("render_scale_auto", d)
		if not undo:
			_msg("3D resolution lowered to %d%% for speed: change in Settings" % to, Color(1, 0.9, 0.5))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_rs_focus = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_rs_focus = true


func _exit_tree() -> void:
	if v3 != null:
		RenderScale.reset(get_viewport())
	AudioFx.leave_battle()


## True unless the flat screen is asked for (stage D4: 3D is the default; `--sea-view=2d` or the web's `?sea-view=2d` forces the 2D one, a
## developer aid; `--sea-view=3d` / `?sea-view=3d` stay accepted).
static func wants_3d() -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--sea-view=3d":
			return true
		if str(a) == "--sea-view=2d":
			return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "sea-view=2d":
					return false
	return true


func is_decided() -> bool:
	return sim != null and sim.is_decided()


# ------------------------------------------------------------------ ticking ---

func _snap_prev() -> void:
	for s in sim.n_units:
		_px[s] = sim.s_x[s] / 1024.0
		_py[s] = sim.s_y[s] / 1024.0
		_ph[s] = sim.heading(s) * TAU / 1024.0


func _process(delta: float) -> void:
	_clock += delta
	if v3 != null:
		_probe_3d()
	if v3 != null and _q_state < 2:
		_quality_measure(delta)
	if _rs_gov != null and _rs_gov.enabled:
		_rs_step(delta)
	if coop != null:
		_coop_step(delta)
	else:
		if sim.ended == 0 or _clock - _decided_at < 6.0:
			_acc += delta * speed_q / 4.0
		var steps := 0
		while _acc >= TICK_SEC and steps < MAX_STEPS:
			_snap_prev()
			sim.step()
			_acc -= TICK_SEC
			steps += 1
		if steps >= MAX_STEPS:
			_acc = 0.0
	_events()
	_wake_t += delta
	if _wake_t >= 0.4:
		_wake_t = 0.0
		for s in sim.n_units:
			var w: PackedVector2Array = _wake[s]
			if deploying():
				w.clear()   # (ships placed in the deployment jump: no wake)
			elif sim.u_state[s] == SeaSim.S_SUNK or sim.u_state[s] == SeaSim.S_FLED:
				if not w.is_empty():
					w.remove_at(0)
			else:
				w.append(_pos(s))
				if w.size() > 14:
					w.remove_at(0)
			_wake[s] = w
	_age_fx(delta)
	_long_press_tick()
	_inset_tick(delta)
	if sim.decided_tick >= 0 and _decided_at < 0.0:
		_decided_at = _clock
	if _decided_at >= 0.0 and not _end_shown and _clock - _decided_at > 3.5:
		_show_end()
	_look.tick(_clock, sim)
	if v3 != null:
		_v3_process(delta)
		v3.update(delta)
		_marks.queue_redraw()
	else:
		_ships.queue_redraw()
		_sky.queue_redraw()
	_hud_step(delta)


## A finger held on one of our ships for LONG_ADD seconds without moving: add mode, and she joins the set.
func _long_press_tick() -> void:
	if _touch.size() != 1 or _dragging or _boxing or _lp_fired or _dep_dragging or not interactive or _clock - _press_t < LONG_ADD:
		return
	var p: Vector2 = _touch.values()[0]
	if p.distance_to(_press_pos) > DRAG_PX:
		return
	var mk := _mark_at(_press_pos)
	if mk >= 0:
		_lp_fired = true
		_count("marks_plate")
		_show_plate(mk, 4.5)   # (a long press on a ship's marks: what they mean)
		return
	var s := v3.ship_at(_press_pos) if v3 != null else _ship_at(_world(_press_pos))
	if s < 0 or sim.u_side[s] != player_side or sim.u_state[s] != SeaSim.S_SAIL:
		return
	if not _mine(s):
		return
	_lp_fired = true
	if not add_mode:
		add_mode = true
		if not selection.has(s):
			selection.append(s)
		arm = ""
		_refresh_bar()
	else:
		toggle_ship(s)
	_update_selection_marks()


func _alpha() -> float:
	if coop != null:
		return _calpha
	return clampf(_acc / TICK_SEC, 0.0, 1.0)


func _pos(s: int) -> Vector2:
	var a := _alpha()
	return Vector2(lerpf(_px[s], sim.s_x[s] / 1024.0, a), lerpf(_py[s], sim.s_y[s] / 1024.0, a))


func _head(s: int) -> float:
	return lerp_angle(_ph[s], sim.heading(s) * TAU / 1024.0, _alpha())


func _wind_to() -> Vector2:
	var a := (sim.w_from + 512) * TAU / 1024.0
	return Vector2(cos(a), sin(a))


# ------------------------------------------------------------------- events ---

## Quality Auto in the 3D view (the land's lives in terrain_layer.gd): after a half second's warm-up the first 3 s of frames are counted;
## under Quality.AUTO_FPS on average turns Low on for the session (the setting stays Auto) and the view drops its swell, bob and wakes.
var _q_state := 0
var _rs_gov: RenderScale.Governor = null   # Auto 3D resolution (null: hand-set, or no 3D view)
var _rs_focus := true
var _q_t := 0.0
var _q_frames := 0


## The web check's self-test (tools: server/cmd/webcheck -sea): about 40 frames after the scene is up, one console line with the frames
## the engine drew, the ships shown and the quality ("SEA3D_PROBE drawn=N ships=M of K quality=high|low").
var _probe_n := 0


func _probe_3d() -> void:
	_probe_n += 1
	if _probe_n != 40:
		return
	var shown := 0
	for n in v3.ships:
		if (n["root"] as Node3D).visible:
			shown += 1
	print("SEA3D_PROBE drawn=%d ships=%d of %d quality=%s" % [Engine.get_frames_drawn(), shown, sim.n_units, "low" if _look.low else "high"])


func _quality_measure(delta: float) -> void:
	if Quality.load_pref() != "auto" or Quality.session_low or "--no-auto-measure" in OS.get_cmdline_user_args():
		_q_state = 2
		return
	_q_t += delta
	if _q_t < 0.5:
		return
	_q_state = 1
	_q_frames += 1
	if _q_t < 0.5 + Quality.MEASURE_S:
		return
	_q_state = 2
	var fps := _q_frames / Quality.MEASURE_S
	print("sea quality: first %.1f s averaged %.1f fps" % [Quality.MEASURE_S, fps])
	if fps < Quality.AUTO_FPS:
		Quality.session_low = true
		v3.apply_quality()
		_msg("Graphics set to Low for speed: change in Settings", Color(1, 0.9, 0.5))


func _events() -> void:
	var cap := SeaSim.EV_CAP
	if sim.ev_n - _ev_seen > cap:
		_ev_seen = sim.ev_n - cap
	while _ev_seen < sim.ev_n:
		var i := _ev_seen % cap
		_ev_seen += 1
		var k := sim.ev_k[i]
		var a := sim.ev_a[i]
		var c := sim.ev_c[i]
		if v3 != null:
			v3.on_event(k, a, sim.ev_b[i], c, sim.ev_d[i], sim.ev_e[i])   # (the 3D effects, stage D3)
		match k:
			SeaSim.EV_BROADSIDE:
				_broadside_fx(a, sim.ev_b[i], c, sim.ev_d[i], sim.ev_e[i])
			SeaSim.EV_BLAST:
				_fx.append(["blast", _pos(a), 0.0, a, 0])
				for j in 14:
					_fx.append(["debris", _pos(a), 0.0, a, j])
				_msg("%s blows up!" % _name(a), Color(1, 0.6, 0.3))
				AudioFx.play("burst", 1.0, 0.0, "art")
			SeaSim.EV_RAM:
				if v3 != null:
					v3.on_ram(a, c)
			SeaSim.EV_GRAPPLE:
				if sim.ev_d[i] == 1:
					_msg("%s joins the boarding of %s!" % [_name(a), _name(c)], Color(1, 0.9, 0.5))
				else:
					_msg("%s grapples %s: boarders away!" % [_name(a), _name(c)], Color(1, 0.9, 0.5))
				AudioFx.play("charge", 0.7, 0.0, "melee")
			SeaSim.EV_TAKEN:
				if a >= 0:
					_msg("%s is taken by %s!" % [_name(c), _name(a)], _side_col(sim.u_side[a]))
				else:
					_msg("%s is taken as a prize." % _name(c), Color(0.9, 0.9, 0.9))
			SeaSim.EV_STRIKE:
				_msg("%s strikes her colours!" % _name(a), Color(0.95, 0.95, 0.95))
			SeaSim.EV_SINK:
				_msg("%s goes down." % _name(a), Color(0.6, 0.8, 1.0))
				for j in 8:
					_fx.append(["debris", _pos(a), 0.0, a, j + 20])
			SeaSim.EV_REPELLED:
				_msg("%s's boarders are thrown back." % _name(a), Color(0.9, 0.8, 0.7))
			SeaSim.EV_FIRE:
				_msg("Fire aboard %s!" % _name(a), Color(1, 0.55, 0.25))
			SeaSim.EV_GROUND:
				_msg("%s runs aground!" % _name(a), Color(0.95, 0.85, 0.6))
			SeaSim.EV_FLED:
				_msg("%s escapes." % _name(a), Color(0.85, 0.85, 0.85))
			SeaSim.EV_DECK_SHOT:
				if a == _inset_m:
					var fi := a * SeaSim.FIG + sim.ev_b[i]
					_dk_smoke.append([Vector2(sim.f_x[fi], sim.f_y[fi]), 0.0, 0.5 + 0.12 * mini(sim.f_n[fi], 6)])
				AudioFx.play("musket", 0.45, 0.0, "volley")
			SeaSim.EV_CAPTAIN:
				var who := a if sim.ev_b[i] == 0 else c
				_msg("The captain of %s falls!" % _name(who), Color(1, 0.8, 0.5))
			SeaSim.EV_DECK_END:
				var res: String = ["", "The deck of %s is taken!" % _name(c), "%s's boarders are thrown back." % _name(a),
					"Both crews are spent: %s and %s cut loose." % [_name(a), _name(c)]][clampi(sim.ev_d[i], 0, 3)]
				if a == _inset_m:
					_inset_end = res.substr(0, 1).to_upper() + res.substr(1)
					_inset_end_t = _clock
				AudioFx.play("unit_break" if sim.ev_d[i] != 1 else "horn_victory", 0.5, 0.0, "state")
			SeaSim.EV_LIT:
				_msg("%s is fired and sent in!" % _name(a), Color(1, 0.5, 0.2))
				AudioFx.play("burst", 0.6, 0.0, "art")
			SeaSim.EV_ABANDON:
				_msg("Her crew take to the boat.", Color(0.9, 0.85, 0.75))
				_fx.append(["boat", _pos(a), 0.0, a, int(sim.heading(a))])
			SeaSim.EV_SMALL_ARMS:
				AudioFx.play("musket", 0.35, 0.0, "volley")  # (2026-11-16) muskets from a tall ship's rail at a craft under her guns
			SeaSim.EV_FS_CONTACT:
				_msg("The %s grapples %s: she is ablaze!" % [ST.name_of(sim.s_type[a]).to_lower(), _name(c)], Color(1, 0.45, 0.2))  # (the fire ship / canoe)
				AudioFx.play("burst", 0.8, 0.0, "art")


func _broadside_fx(s: int, side: int, t: int, hits: int, shot: int) -> void:
	var p := _pos(s)
	var h := _head(s)
	var fwd := Vector2(cos(h), sin(h))
	var sd := Vector2(-fwd.y, fwd.x) * (1.0 if side == 1 else -1.0)
	var ty := sim.s_type[s]
	var ln := float(ST.stat(ty, "len")) * VIS
	var bm := float(ST.stat(ty, "beam")) * VIS
	var guns := ST.stat(ty, "guns")
	var n := clampi(guns / 2 + 1, 1, 12)
	for i in n:
		var f := (float(i) + 0.5) / n - 0.5
		var at := p + fwd * f * ln * 0.75 + sd * (bm * 0.5 + 2.0)
		_puff(at + sd * 4.0, 3.2 + guns * 0.07, sd)
		_fx.append(["flash", at + sd * 2.0, 0.0, 0, 0])
	var tp := _pos(t)
	var d := p.distance_to(tp)
	_fx.append(["shot", p + sd * bm, 0.0, t, shot])
	var miss := clampi(guns - hits, 0, 10)
	var tl := float(ST.stat(sim.s_type[t], "len")) * VIS
	for j in miss:
		var r := Vector2(sin(j * 2.3 + _clock * 7.0), cos(j * 1.7 + _clock * 3.0)) * (tl * 0.6 + 10.0 + (j % 4) * 6.0)
		_fx.append(["splash", tp + r, -d / 450.0 - j * 0.03, 0, 0])
	for j in clampi(hits, 0, 10):
		var r2 := Vector2(sin(j * 1.9), cos(j * 2.9)) * tl * 0.3
		_fx.append(["hit", tp + r2, -d / 450.0 - j * 0.03, shot, 0])
	var cam := _cam_center() if (camera != null or v3 != null) else p
	var vol := clampf(0.35 + guns / 40.0, 0.3, 1.0) * clampf(1.0 - p.distance_to(cam) / 1800.0, 0.25, 1.0)
	AudioFx.play("cannon", vol, clampf((p.x - cam.x) / 900.0, -0.8, 0.8), "art")


func _puff(at: Vector2, sz: float, d: Vector2) -> void:
	_gs.add(at, d, sz * 1.5, sz * 3.5)
	_gs.feed_haze(at, 160.0, 0.05)


func _age_fx(delta: float) -> void:
	var dt := delta * maxf(speed_q / 4.0, 0.0) if speed_q > 0 else 0.0
	_gs.tick(dt, _wind_to() * (2.0 + sim.w_str * 0.03))
	var keep: Array = []
	var cam := _cam_center() if (camera != null or v3 != null) else Vector2.ZERO
	for f in _fx:
		var was_late := float(f[2]) < 0.0
		f[2] = float(f[2]) + dt
		if was_late and float(f[2]) >= 0.0 and (str(f[0]) == "hit" or str(f[0]) == "splash"):
			# a ball lands: a wooden crunch for a hit, a splash for a miss (samples the game has: bolt_impact, whoosh)
			var fp: Vector2 = f[1]
			var near := clampf(1.0 - fp.distance_to(cam) / 1500.0, 0.2, 1.0)
			if str(f[0]) == "hit":
				AudioFx.play("bolt_impact", 0.55 * near, clampf((fp.x - cam.x) / 900.0, -0.8, 0.8), "impact")
			else:
				AudioFx.play("whoosh", 0.22 * near, clampf((fp.x - cam.x) / 900.0, -0.8, 0.8), "splash")
		var life := 1.2
		match str(f[0]):
			"blast":
				life = 3.0
			"debris":
				life = 14.0
			"boat":
				life = 24.0
			"shot":
				life = 0.45
			"flash":
				life = 0.18
			"splash":
				life = 1.4
			"hit":
				life = 1.0
		if float(f[2]) < life:
			keep.append(f)
	_fx = keep
	var km: Array = []
	for m in _msgs:
		m[1] = float(m[1]) + delta
		if float(m[1]) < 4.5:
			km.append(m)
	_msgs = km


func _msg(text: String, col: Color) -> void:
	if col.get_luminance() < 0.35:
		col = col.lightened(0.55)  # (a dark faction colour reads on the sea)
	_msgs.append([text.substr(0, 1).to_upper() + text.substr(1), 0.0, col])
	if _msgs.size() > 4:
		_msgs.remove_at(0)


func _name(s: int) -> String:
	if s < 0 or s >= sim.n_units:
		return "?"
	var d: Dictionary = (scenario.get("units", []) as Array)[s]
	if d.has("nm"):
		return str(d["nm"])
	var own := "your" if sim.u_side[s] == player_side else "the enemy"
	return "%s %s" % [own, ST.name_of(sim.s_type[s]).to_lower()]


func _side_col(side: int) -> Color:
	return side_cols[clampi(side, 0, 1)]


func _ship_col(s: int) -> Color:
	var d: Dictionary = (scenario.get("units", []) as Array)[s]
	if d.has("col"):
		var c: Array = d["col"]
		return Color(float(c[0]), float(c[1]), float(c[2]))
	return _side_col(sim.u_side[s])


# ----------------------------------------------------------------- drawing ---

## The water: one rect over the field and a margin, the whole look in game/sea_water.gdshader
## (drawn once; the shader's uniforms move with SeaLook.tick).
func _draw_water() -> void:
	_water.draw_rect(Rect2(-2000, -2000, float(sim.field_w) + 4000.0, float(sim.field_h) + 4000.0), Color.WHITE)


## The land: one rect over the sim's grid and a margin (the coast goes on past the field), game/sea_land.gdshader.
func _draw_land() -> void:
	_land.draw_rect(Rect2(-900, -900, float(sim.g_w * SeaSim.CELL_M) + 1800.0, float(sim.g_h * SeaSim.CELL_M) + 1800.0), Color.WHITE)


func _view_rect() -> Rect2:
	if camera == null:
		return Rect2(0, 0, sim.field_w, sim.field_h)
	var vs := get_viewport_rect().size / camera.zoom
	return Rect2(camera.get_screen_center_position() - vs * 0.5, vs)


func _draw_ships() -> void:
	var zoom := camera.zoom.x
	var lw := 1.0 / maxf(zoom, 0.15)
	if deploying():
		_draw_zones_2d(zoom, lw)
	# Wakes first.
	for s in sim.n_units:
		var wk: PackedVector2Array = _wake[s]
		if wk.size() < 2:
			continue
		var p := _pos(s)
		var pts := wk.duplicate()
		if sim.u_state[s] != SeaSim.S_SUNK and sim.u_state[s] != SeaSim.S_FLED:
			pts.append(p)
		var bm := float(ST.stat(sim.s_type[s], "beam"))
		_look.draw_wake(_ships, pts, bm, clampf(float(sim.s_spd[s]) / maxf(float(ST.stat(sim.s_type[s], "vmax")) * 10.24, 1.0), 0.0, 1.0), _head(s))
	# Debris and splashes on the water.
	for f in _fx:
		var age := float(f[2])
		if age < 0.0:
			continue
		match str(f[0]):
			"splash":
				var r := 3.0 + age * 9.0
				_ships.draw_circle(f[1], r, Color(0.95, 0.98, 1.0, 0.55 * (1.0 - age / 1.4)))
				if age < 0.35:
					_ships.draw_circle(f[1], 2.5, Color(1, 1, 1, 0.9))
			"boat":
				# The fire ship's crew pulling away from their blazing ship.
				var bh := float(int(f[4])) * TAU / 1024.0 + PI * 0.75
				var bf := Vector2(cos(bh), sin(bh))
				var bp: Vector2 = Vector2(f[1]) + bf * (10.0 + age * 3.2)
				var bsd := Vector2(-bf.y, bf.x)
				var ba := clampf(1.0 - age / 24.0, 0.0, 1.0)
				var boat := PackedVector2Array([bp + bf * 4.5, bp + bsd * 1.6, bp - bf * 3.5 + bsd * 1.3, bp - bf * 3.5 - bsd * 1.3,
					bp - bsd * 1.6])
				_ships.draw_colored_polygon(boat, Color(0.4, 0.27, 0.16, ba))
				var stroke := sin(_clock * 5.0) * 1.5
				for sg in [-1.0, 1.0]:
					_ships.draw_line(bp + bsd * 1.4 * sg, bp + bsd * 4.0 * sg + bf * stroke, Color(0.3, 0.2, 0.1, 0.8 * ba), 0.6)
			"debris":
				var s2 := int(f[3])
				var j := int(f[4])
				var ang := j * 2.4 + s2
				var out := (18.0 if j < 20 else 8.0) + minf(age, 2.0) * (14.0 if j < 20 else 5.0)
				var dp := Vector2(f[1]) + Vector2(cos(ang), sin(ang)) * out + _wind_to() * age * 1.2
				var al := clampf(1.0 - age / 14.0, 0.0, 1.0) * 0.85
				_ships.draw_line(dp, dp + Vector2(cos(ang * 3.0), sin(ang * 3.0)) * (4.0 + j % 4), Color(0.35, 0.24, 0.14, al), 1.8 * lw + 1.0)
	for s in sim.n_units:
		_draw_ship(s, lw)
	# Grapples: lines across, the melee on the decks (sparks), a ring round both.
	for s in sim.n_units:
		var o := sim.s_grap[s]
		if o > s or (o >= 0 and sim.s_grap[o] != s):  # (a dugout joining a boarding: her lines too)
			var a := _draw_pos(s)
			var b := _draw_pos(o)
			for k in 4:
				var off := Vector2(sin(k * 2.1), cos(k * 1.3)) * 7.0
				_ships.draw_line(a + off, b - off, SeaKey.col("grapple", Color.WHITE, 0.95), 1.4 * lw + 0.6)
			var mid := (a + b) * 0.5
			var rad := a.distance_to(b) * 0.5 + float(ST.stat(sim.s_type[s], "len")) * VIS * 0.55
			_ships.draw_arc(mid, rad + 2.0 * sin(_clock * 5.0), 0, TAU, 36, SeaKey.col("board", Color.WHITE, 0.85), 2.5 * lw, true)
			for k2 in 10:
				var ang2 := _clock * 7.0 + k2 * 2.4
				var sp := mid + Vector2(cos(ang2), sin(ang2 * 1.3)) * (4.0 + (k2 % 3) * 5.0)
				var fl := absf(sin(_clock * 13.0 + k2))
				_ships.draw_circle(sp, (1.2 + 1.5 * fl) * lw + 0.6, Color(1, 0.95, 0.6, 0.5 + 0.5 * fl))
	# Orders: courses, targets, the selection.
	_draw_orders(lw)
	if show_orders:
		_draw_order_labels_2d(lw)
	if _ghost_on:
		_draw_ghost_2d(lw)
	# Status marks over the ships.
	var mt := Time.get_ticks_msec() / 1000.0
	for s in sim.n_units:
		var ms := marks.marks_of(sim, s)
		if ms.is_empty():
			continue
		var md := MARK_D * lw
		var ln2 := float(ST.stat(sim.s_type[s], "len")) * VIS
		var mc := _draw_pos(s) + Vector2(0, -(ln2 * 0.5 + 6.0 * lw + md * 0.5))
		var mx := mc.x - ((ms.size() * md + (ms.size() - 1) * md * 0.15) * 0.5) + md * 0.5
		for m in ms:
			StatusMarks.draw_mark(_ships, str(m), Vector2(mx, mc.y), md, mt)
			mx += md * 1.15
	if _boxing:
		var r2 := Rect2(_box_a, _box_b - _box_a).abs()
		_ships.draw_rect(r2, Color(1, 1, 1, 0.12))
		_ships.draw_rect(r2, Color(1, 1, 1, 0.8), false, 1.5 * lw)


func _draw_ship(s: int, lw: float) -> void:
	var st := sim.u_state[s]
	var age_end := (sim.tick - sim.s_end_t[s]) * TICK_SEC if sim.s_end_t[s] >= 0 else 0.0
	if st == SeaSim.S_FLED:
		return
	var sink := 0.0
	if st == SeaSim.S_SUNK:
		if sim.s_blown[s] != 0 or age_end > 6.0:
			return
		sink = clampf(age_end / 6.0, 0.0, 1.0)
	var ty := sim.s_type[s]
	var ln := float(ST.stat(ty, "len")) * VIS
	var bm := float(ST.stat(ty, "beam")) * VIS
	var p := _draw_pos(s)
	var h := _head(s) + sink * 0.5
	var fwd := Vector2(cos(h), sin(h))
	var sd := Vector2(-fwd.y, fwd.x)
	var xf := Transform2D(fwd, sd, p)
	var shrink := 1.0 - sink * 0.35
	var hull := PackedVector2Array([Vector2(ln * 0.5, 0), Vector2(ln * 0.3, bm * 0.5), Vector2(-ln * 0.38, bm * 0.5),
		Vector2(-ln * 0.5, bm * 0.36), Vector2(-ln * 0.5, -bm * 0.36), Vector2(-ln * 0.38, -bm * 0.5), Vector2(ln * 0.3, -bm * 0.5)])
	var oars := ST.stat(ty, "oars") != 0
	if oars:
		hull = PackedVector2Array([Vector2(ln * 0.5, 0), Vector2(ln * 0.25, bm * 0.5), Vector2(-ln * 0.3, bm * 0.5),
			Vector2(-ln * 0.5, 0), Vector2(-ln * 0.3, -bm * 0.5), Vector2(ln * 0.25, -bm * 0.5)])
	var world := PackedVector2Array()
	for v in hull:
		world.append(xf * (v * shrink))
	var fade := 1.0 - sink
	# Shadow / waterline foam.
	var sh := PackedVector2Array()
	for v in hull:
		sh.append(xf * (v * 1.12 * shrink))
	_ships.draw_colored_polygon(sh, Color(0.9, 0.97, 1.0, 0.18 * fade))
	var fire := ST.is_fire(ty)
	var lit := fire and sim.s_lit[s] >= 0
	_ships.draw_colored_polygon(world, Color(COL_HULL.darkened(0.55 if fire else 0.0), fade))
	var deck := PackedVector2Array()
	for v in hull:
		deck.append(xf * (v * 0.78 * shrink))
	var dc := COL_DECK.darkened(0.15 if st != SeaSim.S_SAIL else 0.0)
	if fire:
		dc = Color(0.22, 0.17, 0.12) if lit else Color(0.36, 0.3, 0.22)  # tarred, then charred
	_ships.draw_colored_polygon(deck, Color(dc, fade))
	if fire and not lit and sink == 0.0:
		# Brushwood, tar barrels and brimstone stacked on deck.
		for k in 6:
			var bpos: Vector2 = xf * Vector2((float(k) / 5.0 - 0.5) * ln * 0.6, (0.18 if k % 2 == 0 else -0.18) * bm)
			_ships.draw_circle(bpos, bm * 0.13, Color(0.55, 0.42, 0.2) if k % 3 != 0 else Color(0.25, 0.2, 0.15))
	var col := _ship_col(s)
	var rail := world.duplicate()
	rail.append(world[0])
	_ships.draw_polyline(rail, Color(col, 0.95 * fade), maxf(1.2, bm * 0.12), true)
	if sink > 0.0:
		_ships.draw_arc(p, ln * 0.6 * (0.5 + sink), 0, TAU, 24, Color(0.9, 0.97, 1.0, 0.5 * (1.0 - sink)), 2.0 * lw)
		return
	# Gunports.
	var guns := clampi(ST.stat(ty, "guns"), 0, 18)
	var gp := clampi(guns / 2 + 1, 1, 9) if guns > 0 else 0
	for i in gp:
		var f := (float(i) + 0.5) / gp - 0.5
		for sg in [-1.0, 1.0]:
			_ships.draw_circle(xf * Vector2(f * ln * 0.66, sg * bm * 0.44), maxf(bm * 0.07, 0.6), Color(0.08, 0.06, 0.05))
	# A treasure galleon: the stern castle gilded.
	var d: Dictionary = (scenario.get("units", []) as Array)[s]
	if int(d.get("g", 0)) > 0 or ty == ST.index_of("galleon"):
		var castle := PackedVector2Array([xf * Vector2(-ln * 0.47, -bm * 0.33), xf * Vector2(-ln * 0.3, -bm * 0.38),
			xf * Vector2(-ln * 0.3, bm * 0.38), xf * Vector2(-ln * 0.47, bm * 0.33)])
		_ships.draw_colored_polygon(castle, Color(0.85, 0.7, 0.3) if int(d.get("g", 0)) > 0 else COL_HULL.lightened(0.15))
	if ST.is_galley(ty):
		_draw_galley(s, xf, ln, bm, lw, st)
	elif oars:
		# Paddlers: strokes along both sides.
		for i in 5:
			var f2 := (float(i) + 0.5) / 5.0 - 0.5
			var sw := sin(_clock * 6.0 + i) * 0.4 if st == SeaSim.S_SAIL and sim.s_spd[s] > 50 else 0.0
			for sg2 in [-1.0, 1.0]:
				var a0: Vector2 = xf * Vector2(f2 * ln * 0.7, sg2 * bm * 0.5)
				var a1: Vector2 = xf * Vector2(f2 * ln * 0.7 + sw * bm, sg2 * bm * 1.4)
				_ships.draw_line(a0, a1, Color(0.3, 0.2, 0.1), maxf(0.8, bm * 0.15))
	else:
		_draw_rig(s, xf, ln, bm, lw)
	# Flag at the stern: her colour, white when struck, the captor's when taken.
	var fc := col
	if st == SeaSim.S_STRUCK:
		fc = Color(0.97, 0.97, 0.97)
	elif st == SeaSim.S_TAKEN and sim.s_by[s] >= 0:
		fc = _side_col(sim.s_by[s])
	var fp: Vector2 = xf * Vector2(-ln * 0.5, 0)
	var wt := _wind_to()
	var fl := maxf(ln * 0.22, 5.0)
	var flap := Vector2(-wt.y, wt.x) * sin(_clock * 9.0 + s) * fl * 0.12
	var flag := PackedVector2Array([fp, fp + wt * fl + flap, fp + wt * fl + flap + Vector2(-wt.y, wt.x) * fl * 0.55,
		fp + Vector2(-wt.y, wt.x) * fl * 0.55])
	_ships.draw_colored_polygon(flag, fc)
	_ships.draw_polyline(flag, Color(0, 0, 0, 0.5), 0.6 * lw, true)
	# Fire aboard, by its intensity (a lit fire ship from end to end).
	if sim.s_burn[s] > 0:
		var lv := clampf(float(sim.s_burn[s]) / SeaSim.FIRE_MAX, 0.05, 1.0)
		var nfl := 3 + int(lv * 9.0)
		var wt2 := _wind_to()
		var wp := Vector2(-wt2.y, wt2.x)
		for k in nfl:
			var fpos: Vector2 = xf * Vector2((sin(k * 1.7 + s) * (0.15 + 0.3 * lv)) * ln, cos(k * 2.3) * bm * 0.3)
			var fl2 := (2.0 + 2.5 * absf(sin(_clock * 11.0 + k))) * (0.7 + lv * 0.9)
			# A tongue of flame leaning downwind, flickering; a hot core.
			var lean := wt2 * fl2 * (1.6 + 0.6 * sin(_clock * 13.0 + k * 2.0)) + wp * fl2 * 0.35 * sin(_clock * 9.0 + k)
			var tongue := PackedVector2Array([fpos - wp * fl2 * 0.8, fpos - wt2 * fl2 * 0.5, fpos + wp * fl2 * 0.8, fpos + lean])
			_ships.draw_colored_polygon(tongue, Color(1.0, 0.35 + 0.25 * absf(sin(_clock * 7.0 + k)), 0.08, 0.85))
			var core := PackedVector2Array([fpos - wp * fl2 * 0.4, fpos - wt2 * fl2 * 0.25, fpos + wp * fl2 * 0.4, fpos + lean * 0.55])
			_ships.draw_colored_polygon(core, Color(1.0, 0.85, 0.4, 0.9))
		if lv > 0.3:
			# Embers blowing off downwind.
			for k2 in int(lv * 8.0):
				var ph := fposmod(_clock * 0.9 + k2 * 0.37 + s * 0.13, 1.0)
				var ep: Vector2 = p + wt2 * (ph * ln * 1.4) + wp * sin(k2 * 2.1 + _clock) * bm * 0.8
				_ships.draw_circle(ep, 0.6 + (1.0 - ph) * 0.8, Color(1.0, 0.7, 0.3, 0.9 * (1.0 - ph)))
	# Selection ring and a small health bar for every ship.
	if selection.has(s):
		_ships.draw_arc(p, ln * 0.62 + 4.0, 0, TAU, 32, SeaKey.col("selected", _side_col(sim.u_side[s]), 0.95), 2.0 * lw, true)
	if st == SeaSim.S_SAIL:
		var bw := maxf(ln, 26.0 * lw)
		var bp := p + Vector2(-bw * 0.5, -ln * 0.55 - 10.0 * lw)
		var hp := float(sim.s_hull[s]) / sim.s_hull0[s]
		var cp := float(sim.s_crew[s]) / maxi(sim.s_crew0[s], 1)
		_ships.draw_rect(Rect2(bp, Vector2(bw, 3.5 * lw)), Color(0, 0, 0, 0.55))
		_ships.draw_rect(Rect2(bp, Vector2(bw * hp, 3.5 * lw)), Color(0.45, 0.85, 0.4) if hp > 0.5 else Color(0.95, 0.7, 0.25) if hp > 0.25 else Color(0.95, 0.3, 0.25))
		_ships.draw_rect(Rect2(bp + Vector2(0, 4.0 * lw), Vector2(bw, 2.5 * lw)), Color(0, 0, 0, 0.55))
		_ships.draw_rect(Rect2(bp + Vector2(0, 4.0 * lw), Vector2(bw * cp, 2.5 * lw)), Color(0.6, 0.75, 1.0))
		_ships.draw_rect(Rect2(bp + Vector2(-5.0 * lw, 0), Vector2(3.5 * lw, 6.5 * lw)), _side_col(sim.u_side[s]))


## (R2, Rome's navy) A galley: banks of oars along both sides, a bronze ram at the
## bow, one mast with the sail furled on its yard. The oars sweep with the stroke
## (rest: shipped; cruise: slow; dash: quick); no animation beyond that.
func _draw_galley(s: int, xf: Transform2D, ln: float, bm: float, lw: float, st: int) -> void:
	var ty := sim.s_type[s]
	var n := clampi(int(ln / (bm * 0.9)), 6, 16)
	var rate := 0.0
	if st == SeaSim.S_SAIL and sim.s_spd[s] > 50:
		rate = 5.0 if sim.s_sail[s] == 2 else 2.8
	var oar_col := Color(0.32, 0.22, 0.12)
	var ow := maxf(0.8 * lw, bm * 0.13)
	for i in n:
		var f2 := (float(i) + 0.5) / n - 0.5
		var sw := sin(_clock * rate + i * 0.55) * 0.32 if rate > 0.0 else 0.0
		var x := f2 * ln * 0.72
		for sg in [-1.0, 1.0]:
			var a0: Vector2 = xf * Vector2(x, sg * bm * 0.5)
			var a1: Vector2 = xf * Vector2(x + sw * bm * 1.1 - 0.35 * bm, sg * bm * (1.35 if rate > 0.0 else 0.95))
			_ships.draw_line(a0, a1, oar_col, ow)
	if ST.stat(ty, "ram") > 0:
		var ram := PackedVector2Array([xf * Vector2(ln * 0.5, 0), xf * Vector2(ln * 0.43, bm * 0.14), xf * Vector2(ln * 0.43, -bm * 0.14)])
		_ships.draw_colored_polygon(ram, Color(0.72, 0.5, 0.22))
		_ships.draw_line(xf * Vector2(ln * 0.5, 0), xf * Vector2(ln * 0.56, 0), Color(0.72, 0.5, 0.22), maxf(1.0, bm * 0.12))
	if ST.stat(ty, "corvus") != 0:
		# The boarding bridge: a pale plank stowed upright at the bow, a bar across the mast's foot.
		var base: Vector2 = xf * Vector2(ln * 0.30, 0)
		_ships.draw_line(base, xf * Vector2(ln * 0.46, 0), Color(0.86, 0.80, 0.62), maxf(1.6, bm * 0.3))
		_ships.draw_line(xf * Vector2(ln * 0.42, 0), xf * Vector2(ln * 0.46, 0), Color(0.15, 0.12, 0.1), maxf(2.0, bm * 0.34))   # the iron spike
		_ships.draw_circle(base, bm * 0.16, Color(0.2, 0.14, 0.1))
	# One mast, the sail furled along its yard.
	var rig_a: Vector2 = xf * Vector2(ln * 0.06, -bm * 0.46)
	var rig_b: Vector2 = xf * Vector2(ln * 0.06, bm * 0.46)
	_ships.draw_line(rig_a, rig_b, Color(COL_SAIL.darkened(0.1), 0.95), maxf(1.2, bm * 0.14))
	_ships.draw_circle(xf * Vector2(ln * 0.06, 0), bm * 0.12, Color(0.25, 0.17, 0.1))


## Masts and sails: square sails braced round with the wind (fore-and-aft
## on a sloop), bellied by the drive, torn and fewer as the rigging goes,
## furled when she heaves to or strikes.
## Where ship s is drawn: her place, but a boarder lying alongside is drawn
## clear of her prize (the hulls are drawn VIS x their size).
func _draw_pos(s: int) -> Vector2:
	var p := _pos(s)
	var o := sim.s_grap[s]
	if o < 0 or sim.s_boarder[s] == 0:
		return p
	var d := p - _pos(o)
	if d.length() < 0.01:
		d = Vector2.RIGHT
	var extra := (VIS - 1.0) * (ST.stat(sim.s_type[s], "beam") + ST.stat(sim.s_type[o], "beam")) * 0.5 + 1.0
	return p + d.normalized() * extra


func _draw_rig(s: int, xf: Transform2D, ln: float, bm: float, lw: float) -> void:
	var ty := sim.s_type[s]
	var one := ST.masts(ty) == 1   # (the sloop's fore-and-aft rig)
	var masts: Array = [0.3, 0.02, -0.25]
	if one:
		masts = [0.12]
	elif ST.masts(ty) == 2:
		masts = [0.22, -0.12]
	var rig := float(sim.s_rig[s]) / maxi(sim.s_rig0[s], 1)
	var furled := sim.s_sail[s] == 0 or sim.u_state[s] != SeaSim.S_SAIL
	var h := sim.heading(s)
	var rel := FM.angle_diff(h, (sim.w_from + 512) & 1023)   # 0: running, +-512: head to wind
	var drv := sim.drive(s, h) / 100.0
	var wt := _wind_to()
	var span := bm * 1.9
	var brace := clampf(rel * 0.55, -150.0, 150.0) * TAU / 1024.0
	for i in masts.size():
		var mp: Vector2 = xf * Vector2(float(masts[i]) * ln, 0)
		if rig < 0.3 and i > 0:
			# Shot away: a stump and wreckage alongside.
			_ships.draw_circle(mp, bm * 0.1, Color(0.2, 0.13, 0.08))
			continue
		if one:
			# The boom swings to leeward.
			var off := absi(FM.angle_diff(h, sim.w_from))
			var swing := clampf((512 - off) * 0.45, 20.0, 230.0) * TAU / 1024.0
			var lee := 1.0 if FM.angle_diff(h, sim.w_from) < 0 else -1.0
			var aft: Vector2 = (xf.basis_xform(Vector2(-1, 0))).rotated(lee * swing)
			var tip := mp + aft * ln * 0.55
			if furled:
				_ships.draw_line(mp, tip, Color(COL_SAIL, 0.9), 1.6 * lw)
			else:
				var belly := Vector2(-aft.y, aft.x) * lee * -1.0 * ln * 0.12 * drv
				var tri := PackedVector2Array([mp, mp + (tip - mp) * 0.5 + belly, tip, mp + (tip - mp) * 0.5 + belly * 0.4])
				_ships.draw_colored_polygon(tri, Color(COL_SAIL, 0.95))
				_ships.draw_polyline(PackedVector2Array([mp, mp + (tip - mp) * 0.5 + belly, tip]), Color(0, 0, 0, 0.25), 0.6 * lw)
			_ships.draw_circle(mp, bm * 0.12, Color(0.25, 0.17, 0.1))
			continue
		var yard: Vector2 = xf.basis_xform(Vector2(0, 1)).rotated(brace)
		var a := mp - yard * span * 0.5
		var b := mp + yard * span * 0.5
		if furled:
			_ships.draw_line(a, b, Color(COL_SAIL.darkened(0.1), 0.95), maxf(1.2, bm * 0.14))
		else:
			var fwd: Vector2 = xf.basis_xform(Vector2(1, 0))
			var belly2 := (fwd * 0.75 + wt * 0.25).normalized() * bm * (0.25 + 0.55 * drv) * (0.6 + 0.4 * rig)
			var sail := PackedVector2Array()
			for k in 9:
				var t := float(k) / 8.0
				sail.append(a.lerp(b, t) + belly2 * sin(t * PI))
			for k in 9:
				var t2 := 1.0 - float(k) / 8.0
				sail.append(a.lerp(b, t2) + belly2 * sin(t2 * PI) * 0.35)
			_ships.draw_colored_polygon(sail, Color(COL_SAIL, 0.96))
			_ships.draw_polyline(sail.slice(0, 9), Color(0, 0, 0, 0.22), 0.6 * lw)
			# Holes as the rigging is shot through.
			var holes := int((1.0 - rig) * 6.0)
			for k2 in holes:
				var hp := a.lerp(b, fposmod(k2 * 0.37 + s * 0.11, 1.0)) + belly2 * (0.4 + 0.3 * sin(k2 * 3.1))
				_ships.draw_circle(hp, maxf(bm * 0.09, 0.7), Color(0.12, 0.3, 0.4, 0.85))
		_ships.draw_circle(mp, bm * 0.11, Color(0.25, 0.17, 0.1))


func _draw_orders(lw: float) -> void:
	for s in sim.n_units:
		if sim.u_side[s] != player_side or sim.u_state[s] != SeaSim.S_SAIL:
			continue
		var sel := selection.has(s)
		var al := 0.9 if (sel or show_orders) else 0.35
		var p := _pos(s)
		match sim.s_mode[s]:
			SeaSim.M_GOTO:
				var g := Vector2(sim.s_tx[s], sim.s_ty[s]) / 1024.0
				var pts := course_points(s)
				var flag := _side_col(sim.u_side[s])
				for i in range(1, pts.size()):
					_dashed(pts[i - 1], pts[i], SeaKey.col("course", flag, al), 1.6 * lw, 10.0 * lw)
				_ships.draw_arc(g, 9.0 * lw + 3.0, 0, TAU, 20, SeaKey.col("waypoint", flag, al), 1.6 * lw)
			SeaSim.M_ENGAGE, SeaSim.M_BOARD:
				var t := sim.s_tgt[s]
				if t >= 0:
					var tp := _pos(t)
					var c := SeaKey.col("attack" if sim.s_mode[s] == SeaSim.M_ENGAGE else "board", Color.WHITE, al)
					_dashed(p, tp, c, 1.6 * lw, 8.0 * lw)
					var tl := float(ST.stat(sim.s_type[t], "len")) * VIS
					_ships.draw_arc(tp, tl * 0.62 + 6.0, 0, TAU, 28, c, 2.0 * lw, true)
			SeaSim.M_FIRE:
				var tf := sim.s_tgt[s]
				if tf >= 0:
					var tpf := _pos(tf)
					var cf := SeaKey.col("fire", Color.WHITE, al)
					_dashed(p, tpf, cf, 2.0 * lw, 6.0 * lw)
					_ships.draw_arc(tpf, float(ST.stat(sim.s_type[tf], "len")) * VIS * 0.62 + 8.0, 0, TAU, 28, cf, 2.4 * lw, true)
					if sim.s_lit[s] < 0:
						_ships.draw_arc(p, float(SeaSim.FS_LIGHT_M), 0, TAU, 48, SeaKey.col("fire", Color.WHITE, al * 0.25), 1.2 * lw)
			SeaSim.M_FLEE:
				var fpts := course_points(s)
				for i in range(1, fpts.size()):
					_dashed(fpts[i - 1], fpts[i], SeaKey.col("flee", Color.WHITE, al * 0.8), 1.4 * lw, 6.0 * lw)
			SeaSim.M_HEAD:
				if show_orders:
					var hp := p + Vector2.from_angle(sim.s_tx[s] * TAU / 1024.0) * 160.0
					_dashed(p, hp, SeaKey.col("course", _side_col(sim.u_side[s]), al), 1.6 * lw, 10.0 * lw)
		if sel:
			# The broadsides' arcs and reach, loaded (white) or reloading (dim).
			var h := sim.heading(s)
			for k in 2:
				var ctr := ((h - 256) if k == 0 else (h + 256)) * TAU / 1024.0
				var rng := float(sim.shot_range(s, sim.s_ld[s * 2 + k]))
				var half := SeaSim.ARC * TAU / 1024.0
				var loaded := sim.s_rl[s * 2 + k] == 0
				var ac := SeaKey.col("arcs", Color.WHITE, 0.4 if loaded else 0.12)
				_ships.draw_arc(p, rng, ctr - half, ctr + half, 16, ac, 1.4 * lw)
				_ships.draw_line(p, p + Vector2(cos(ctr - half), sin(ctr - half)) * rng, ac, 1.0 * lw)
				_ships.draw_line(p, p + Vector2(cos(ctr + half), sin(ctr + half)) * rng, ac, 1.0 * lw)
				var dz := float(SeaView3D.dead_zone_shown(sim, s))
				if dz > 0.0:
					# (2026-11-16) The dead zone: a dashed inner arc.
					for i in 8:
						var a0 := ctr - half + 2.0 * half * float(i) / 8.0
						_ships.draw_arc(p, dz, a0, a0 + half / 8.0, 4, ac, 1.2 * lw)


## (2026-11-26) The Orders overlay's labels, one per ship that has an order: [world point, text, ship]. The same list for the 2D and
## the 3D screen ("Sloop 2: Sail, abreast 2/6", "Frigate 1: Board the enemy galleon", "Sloop 3: Fire at ...", "Flee", "Heading",
## "Grappled with ..."). The formation's place is the view's own record of the last sail order (`_form_rec`), shown while the ship
## is still sailing to that very place.
func order_labels() -> Array:
	var out: Array = []
	for s in sim.n_units:
		if sim.u_side[s] != player_side or sim.u_state[s] != SeaSim.S_SAIL:
			continue
		var nm := _card_short(s)
		if sim.s_grap[s] >= 0:
			out.append([_pos(s), "%s: %s %s" % [nm, "boarding" if sim.s_boarder[s] != 0 else "repelling", _name(sim.s_grap[s])], s])
			continue
		match sim.s_mode[s]:
			SeaSim.M_GOTO:
				var g := Vector2(sim.s_tx[s], sim.s_ty[s]) / 1024.0
				var txt := "%s: Sail" % nm
				if _form_rec.has(s):
					var r: Dictionary = _form_rec[s]
					if absf(g.x - float(r["x"])) <= 1.5 and absf(g.y - float(r["y"])) <= 1.5:
						var kind := "abreast" if r["kind"] == "abreast" else ("ahead" if r["kind"] == "ahead" else "as they were")
						txt += ", %s %d/%d" % [kind, r["rank"], r["n"]]
				out.append([g, txt, s])
			SeaSim.M_ENGAGE, SeaSim.M_BOARD, SeaSim.M_FIRE:
				var t: int = sim.s_tgt[s]
				if t >= 0:
					var verb: String = {SeaSim.M_ENGAGE: "Engage", SeaSim.M_BOARD: "Board", SeaSim.M_FIRE: "Fire at"}[sim.s_mode[s]]
					out.append([_pos(t), "%s: %s %s" % [nm, verb, _name(t)], s])
			SeaSim.M_FLEE:
				out.append([Vector2(sim.s_flee_x[s], sim.s_flee_y[s]) / 1024.0 if sim.s_flee_x[s] >= 0 else _pos(s), "%s: Flee" % nm, s])
			SeaSim.M_HEAD:
				out.append([_pos(s) + Vector2.from_angle(sim.s_tx[s] * TAU / 1024.0) * 160.0, "%s: Heading" % nm, s])
	return out


const ORDER_FS := 12

func _draw_order_labels_2d(lw: float) -> void:
	var font := ThemeDB.fallback_font
	for l in order_labels():
		var at: Vector2 = l[0]
		var txt: String = l[1]
		_ships.draw_set_transform(at + Vector2(10.0, -8.0) * lw, 0.0, Vector2(lw, lw))
		_ships.draw_string_outline(font, Vector2.ZERO, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, ORDER_FS, 4, Color(0, 0, 0, 0.85))
		_ships.draw_string(font, Vector2.ZERO, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, ORDER_FS, Color(1, 0.96, 0.8))
	_ships.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## (3D) The same labels on the HUD from projected points.
func _draw_order_labels_3d() -> void:
	var font := ThemeDB.fallback_font
	var vp := v3.vp_size()
	for l in order_labels():
		var a: Vector2 = v3.project(l[0], 0.0) + Vector2(10.0, -8.0)
		if a.x < -200.0 or a.y < -20.0 or a.x > vp.x + 20.0 or a.y > vp.y + 20.0:
			continue
		var txt: String = l[1]
		_marks.draw_string_outline(font, a, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, ORDER_FS, 4, Color(0, 0, 0, 0.85))
		_marks.draw_string(font, a, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, ORDER_FS, Color(1, 0.96, 0.8))


func _dashed(a: Vector2, b: Vector2, c: Color, w: float, dash: float) -> void:
	var d := a.distance_to(b)
	if d < 1.0:
		return
	var n := int(d / (dash * 2.0)) + 1
	for i in n:
		var t0 := float(i) * dash * 2.0 / d
		var t1 := minf(t0 + dash / d, 1.0)
		_ships.draw_line(a.lerp(b, t0), a.lerp(b, t1), c, w)


## The course ship s will sail to its goal, as points in metres: straight
## there on any heading (sailing without tacking, 2026-11-12).
func course_points(s: int) -> PackedVector2Array:
	var g := Vector2(sim.s_tx[s], sim.s_ty[s]) / 1024.0
	if sim.s_mode[s] == SeaSim.M_FLEE:
		g = Vector2(sim.s_flee_x[s], sim.s_flee_y[s]) / 1024.0
	return PackedVector2Array([_pos(s), g])


func _draw_rose() -> void:
	var h := _rose.size.y if _rose.size.y > 10.0 else 42.0
	var c := Vector2(22, h * 0.5)
	var r := minf(h * 0.5 - 3.0, 18.0)
	_rose.draw_circle(c, r + 3, Color(0, 0, 0, 0.45))
	_rose.draw_arc(c, r, 0, TAU, 32, Color(1, 1, 1, 0.6), 1.5, true)
	var yaw := v3.yaw if v3 != null else 0.0   # (3D: the rose turns with the table, north where north is)
	for i in 4:
		var a := i * PI / 2.0 - PI / 2.0 + yaw
		_rose.draw_line(c + Vector2(cos(a), sin(a)) * (r - 4), c + Vector2(cos(a), sin(a)) * r, Color(1, 1, 1, 0.6), 1.5)
	if v3 != null:
		_rose.draw_string(ThemeDB.fallback_font, c + Vector2(0, -1).rotated(yaw) * (r - 6) + Vector2(-3.0, 3.5), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.8))
	else:
		_rose.draw_string(ThemeDB.fallback_font, c + Vector2(-3.5, -r + 10), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.8))
	var wt := _wind_to().rotated(yaw)
	var tail := c - wt * (r - 3)
	var tip := c + wt * (r - 3)
	_rose.draw_line(tail, tip, SeaKey.col("wind"), 2.5, true)
	var side := Vector2(-wt.y, wt.x)
	_rose.draw_colored_polygon(PackedVector2Array([tip + wt * 2, tip - wt * 7 + side * 5, tip - wt * 7 - side * 5]), SeaKey.col("wind"))
	var brg := SeaSim.angle_to_bearing(sim.w_from)
	var names := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var nm: String = names[int(round(brg / 45.0)) % 8]
	var force := "light" if sim.w_str < 40 else "moderate" if sim.w_str < 65 else "fresh" if sim.w_str < 85 else "strong"
	var secs := sim.tick / 10
	_rose.draw_string(ThemeDB.fallback_font, Vector2(48, h * 0.5 - 2), ("Wind %s" if get_viewport_rect().size.x < 520.0 else "Wind from %s") % nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	_rose.draw_string(ThemeDB.fallback_font, Vector2(48, h * 0.5 + 12), "%s  %d:%02d" % [force, secs / 60, secs % 60], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.8, 0.85, 0.9))


func _draw_sky() -> void:
	var zoom := camera.zoom.x
	var lw := 1.0 / maxf(zoom, 0.15)
	var wt := _wind_to()
	var drift := wt * (2.0 + sim.w_str * 0.03)
	# Smoke (the land battle's gun-smoke look, drifting with this wind).
	_gs.draw(_sky, drift, _view_rect().grow(60.0), 120.0, BattleLook.is_diorama())
	# Smoke columns over burning ships.
	for s in sim.n_units:
		if sim.s_burn[s] > 0 and sim.u_state[s] != SeaSim.S_SUNK:
			var p2 := _pos(s)
			var lv := clampf(float(sim.s_burn[s]) / SeaSim.FIRE_MAX, 0.1, 1.0)
			var np := 4 + int(lv * 8.0)
			for k in np:
				var t := fposmod(_clock * 0.35 + float(k) / np, 1.0)
				var c := p2 + drift * t * (10.0 + 18.0 * lv) + Vector2(sin(k * 1.3 + _clock), 0) * 3.0
				_sky.draw_circle(c, (4.0 + t * 16.0) * (0.7 + lv * 0.9), Color(0.16, 0.14, 0.13, (0.35 + 0.3 * lv) * sin(PI * t)))
	for f2 in _fx:
		var age := float(f2[2])
		if age < 0.0:
			continue
		match str(f2[0]):
			"flash":
				_sky.draw_circle(f2[1], 3.5 * (1.0 - age / 0.18) + 1.0, Color(1.0, 0.85, 0.4, 0.95))
			"shot":
				var t2 := int(f2[3])
				var to := _pos(t2)
				var fr := clampf(age / 0.45, 0.0, 1.0)
				var a2: Vector2 = Vector2(f2[1]).lerp(to, fr)
				var col := Color(0.15, 0.15, 0.15, 0.7) if int(f2[4]) == ST.SHOT_ROUND else Color(0.3, 0.25, 0.2, 0.7)
				_sky.draw_line(a2, Vector2(f2[1]).lerp(to, maxf(fr - 0.15, 0.0)), col, 1.4 * lw)
			"hit":
				var r2 := 2.0 + age * 8.0
				var hc := Color(0.35, 0.22, 0.12, 0.8 * (1.0 - age)) if int(f2[3]) != ST.SHOT_GRAPE else Color(0.7, 0.2, 0.15, 0.7 * (1.0 - age))
				_sky.draw_circle(f2[1], r2, hc)
			"blast":
				var s3 := int(f2[3])
				var fa := age / 3.0
				var rr := 20.0 + 90.0 * sqrt(fa)
				# The shock ring, the fireball, then a pall of smoke drifting off.
				_sky.draw_arc(f2[1], rr * 1.4, 0, TAU, 40, Color(1, 1, 1, 0.55 * maxf(1.0 - fa * 2.0, 0.0)), 3.0 * lw)
				if fa > 0.12:
					for k2 in 7:
						var ang := k2 * 0.9 + s3
						var c2: Vector2 = Vector2(f2[1]) + drift * age * 5.0 + Vector2(cos(ang), sin(ang)) * (12.0 + 30.0 * fa)
						_sky.draw_circle(c2, 14.0 + 26.0 * fa, Color(0.28, 0.26, 0.25, 0.55 * (1.0 - fa)))
				var fb := maxf(1.0 - fa * 2.2, 0.0)
				_sky.draw_circle(f2[1], rr * 0.9, Color(1.0, 0.5, 0.12, 0.75 * fb))
				_sky.draw_circle(f2[1], rr * 0.6, Color(1.0, 0.78, 0.3, 0.85 * fb))
				_sky.draw_circle(f2[1], rr * 0.3, Color(1.0, 1.0, 0.85, 0.95 * maxf(1.0 - fa * 4.0, 0.0)))


# --------------------------------------------------------------------- HUD ---

func _info_text() -> String:
	if deploying():
		var nsel := selected_live().size()
		if nsel == 0:
			return "Deployment: tap a ship of yours (a double tap takes the fleet), then tap inside the blue zone to place her, or drag her there."
		return "Deployment: %d ship%s selected. Tap inside the blue zone to place %s (%s), drag a ship to move her, or pick a formation in the bar." % [
			nsel, "" if nsel == 1 else "s", "her" if nsel == 1 else "them", "her own heading" if nsel == 1 else str(DEP_FORMS[_dep_form_index()][0]).to_lower()]
	var mine: Array[int] = []
	for s in selection:
		if sim.u_state[s] == SeaSim.S_SAIL:
			mine.append(s)
	if mine.is_empty():
		var f := [sim.fighting(0), sim.fighting(1)]
		if coop != null and coop.ls == null:
			return "Waiting for the battle to start."
		return "Tap a ship of yours to command it. %s: %d fighting; the enemy: %d." % [side_names[player_side], f[player_side], f[1 - player_side]]
	if mine.size() > 1:
		return "%d ships selected. Tap the sea to sail (%s), an enemy to engage%s." % [mine.size(), str(FORMS[_form_index()][0]).to_lower(), " (Board armed: tap an enemy)" if arm == "board" else ""]
	var s := mine[0]
	var mode: String = ["holding her course", "sailing to the mark", "engaging", "closing to board", "running for it", "holding a heading",
		"sent in: lit within %d m" % SeaSim.FS_LIGHT_M][sim.s_mode[s]]
	if ST.is_fire(sim.s_type[s]) and sim.s_lit[s] >= 0:
		mode = "ablaze, her helm lashed" if sim.s_aband[s] != 0 else "ablaze, steering for her mark"
	if sim.s_grap[s] >= 0:
		mode = "grappled: boarding" if sim.s_boarder[s] != 0 else "grappled: repelling boarders"
	if sim.s_douse[s] != 0:
		mode += ", all hands dousing the fire (guns silent)"
	elif sim.s_burn[s] > 0 and not ST.is_fire(sim.s_type[s]):
		mode += ", on fire"
	if ST.is_galley(sim.s_type[s]):
		# (R2) A galley: the stroke, the dash meter, the ram and the bridge.
		var ty := sim.s_type[s]
		var stroke: String = ["resting on her oars", "cruising (%d %%)" % SeaSim.CRUISE_PCT, "ramming speed"][sim.s_sail[s]]
		var gl := "%s: hull %d%%, crew %d; %.1f kn, %s, %s" % [_card_name(s), sim.s_hull[s] * 100 / sim.s_hull0[s], sim.s_crew[s],
			sim.s_spd[s] * 10.0 / 1024.0 * 1.94, stroke, mode]
		if ST.stat(ty, "dash") > 0:
			gl += "; dash meter %d of %d s" % [sim.s_dash[s] / 10, ST.stat(ty, "dash")]
		if ST.stat(ty, "ram") > 0:
			gl += ", ram %s" % ("ready" if sim.tick - sim.s_ram_t[s] >= SeaSim.RAM_COOL else "cooling")
		if ST.stat(ty, "corvus") != 0:
			gl += ", corvus %s" % ("ready" if sim.tick - sim.s_cv_t[s] >= SeaSim.CORVUS_COOL else "hauled up")
		return gl + ("; Board armed: tap an enemy" if arm == "board" else "") + "."
	var sails: String = ["hove to", "battle sail", "full sail"][sim.s_sail[s]]
	# The first time a setting shows, its speed share too ("battle sail (75 %)").
	if not _pct_shown.has(sim.s_sail[s]):
		_pct_shown[sim.s_sail[s]] = _clock
	if _clock - float(_pct_shown[sim.s_sail[s]]) < PCT_SEC:
		sails += " (%d %%)" % SeaSim.SAIL_PCT[sim.s_sail[s]]
	var bs := ""
	for k in 2:
		var rl := sim.s_rl[s * 2 + k]
		bs += "%s %s" % [["port", "starboard"][k], ("loaded (%s)" % ST.SHOT_NAMES[sim.s_ld[s * 2 + k]].to_lower()) if rl == 0 else "%d s" % int(ceil(rl / float(maxi(sim._crew_rate(s), 1)) / 10.0))]
		if k == 0:
			bs += ", "
	var spd := sim.s_spd[s] * 10.0 / 1024.0
	return "%s: hull %d%%, crew %d, rig %d%%; %.1f kn, %s, %s; %s%s." % [_card_name(s), sim.s_hull[s] * 100 / sim.s_hull0[s],
		sim.s_crew[s], sim.s_rig[s] * 100 / maxi(sim.s_rig0[s], 1), spd * 1.94, sails, mode, bs,
		"; Board armed: tap an enemy" if arm == "board" else ""]


## A telemetry counter of this battle's inputs (view only): kept in
## input_counts and sent as a "sea_input" record.
func _count(key: String) -> void:
	input_counts[key] = int(input_counts.get(key, 0)) + 1
	var tele := get_node_or_null("/root/Telemetry")
	if tele != null:
		tele.event("sea_input", {"key": key, "n": int(input_counts[key]), "tick": sim.tick})


func _open_book(at := -1) -> void:
	if book.visible:
		return
	var s := at
	if s < 0:
		for x in selection:
			s = x
			break
	if s < 0:
		for u in sim.n_units:
			if sim.u_side[u] == player_side:
				s = u
				break
	_ghost_clear()
	_close_plate()
	if coop == null and speed_q != 0:
		_book_resume = speed_q  # (solo: the battle waits while the book is open)
		speed_q = 0
	book.open(sim, s)


func _book_closed() -> void:
	if _book_resume > 0 and speed_q == 0:
		speed_q = _book_resume
	_book_resume = -1


func _orders_all(typ: int, extra: Dictionary) -> void:
	_undo_begin(_undo_label(typ))
	for s in selection:
		if sim.u_side[s] != player_side or sim.u_state[s] != SeaSim.S_SAIL or not _mine(s):
			continue
		var o := {"tick": sim.tick, "type": typ, "unit": s}
		o.merge(extra)
		order(o)
	AudioFx.click()
	# The bar shows the new setting once the order is applied (next tick).
	get_tree().create_timer(0.15).timeout.connect(_refresh_bar)


func _undo_label(typ: int) -> String:
	match typ:
		SeaSim.O_SAILS:
			return "Sail setting"
		SeaSim.O_SHOT:
			return "Shot"
		SeaSim.O_FIRE:
			return "Fire"
		SeaSim.O_HOLD:
			return "Hold course"
		SeaSim.O_FLEE:
			return "Flee"
		SeaSim.O_DOUSE:
			return "Douse"
		SeaSim.O_LIGHT:
			return "Light her"
	return "Order"


## Issue a sim order (solo: straight into the sim at its current tick; live
## co-op: through the lockstep, for this player's own ships only).
func order(o: Dictionary) -> void:
	if not interactive or sim.decided_tick >= 0:
		return
	if coop != null:
		if not coop.can_issue():
			return
		var u := int(o.get("unit", -1))
		if u >= 0 and not coop.can_order(u):
			_not_mine_hint(u)
			return
		coop.issue(o)
		return
	sim.queue_order(o)


func _set_speed(q: int) -> void:
	speed_q = q
	AudioFx.click()


## A speed button: solo it applies; live co-op II asks to pause / resume and
## a speed is a vote (Lockstep), applied at its frame when agreed.
func _on_speed(q: int) -> void:
	if coop == null:
		_set_speed(q)
		return
	AudioFx.click()
	var ls = coop.ls
	if ls == null:
		return
	if q == 0:
		coop.request_pause()
		return
	if ls.paused != 0:
		coop.request_pause()  # (a speed while paused: resume first)
	var mine: bool = ls.vote_speed_by == coop.me
	if mine and q == ls.vote_speed_q:
		return
	if q == ls.speed_q:
		if mine:
			coop.request_speed(ls.vote_speed_q)  # (choosing the speed in force withdraws the proposal)
		return
	coop.request_speed(q)


# ------------------------------------------------------------- the ending ---

# ------------------------------------------------------------------- HUD ---
# (2026-11-13) The land's HUD over the sea (game/sea_hud.gd): this script wires its signals to the sea's orders and
# feeds it the sea sim's state. docs/design/ui.md "The sea battle HUD in line with the land's".

## The wind's plate lines (after the weather's): the rose in words and the rule of the wind.
func _wind_lines() -> PackedStringArray:
	var brg := SeaSim.angle_to_bearing(sim.w_from)
	var names := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	var force := "light" if sim.w_str < 40 else "moderate" if sim.w_str < 65 else "fresh" if sim.w_str < 85 else "strong"
	var out := PackedStringArray()
	out.append("Wind from the %s, a %s breeze (the rose shows it; it can shift)." % [names[int(round(brg / 45.0)) % 8], force])
	out.append("A ship under sail goes at 55 % of her speed dead upwind, 75 % at 45 degrees to the wind and 100 % from the beam aft, the angles between in steps. Nothing else: no tacking, she sails straight to her goal on any heading.")
	out.append("Galleys and canoes row: the wind does not change their speed.")
	return out


func _build_hud() -> void:
	hud = SeaHud.new()
	add_child(hud)
	_hud = hud
	hud.build_sea(sim, player_side, interactive, title_text, CData.pack, v3 != null, str(scenario.get("weather", "")), _wind_lines())
	var root: Control = hud._root
	_rose = hud.rose
	_rose.custom_minimum_size = Vector2(176, 42)
	_rose.draw.connect(_draw_rose)
	if v3 != null:
		_marks = Control.new()
		_marks.name = "sea_marks"
		_marks.set_anchors_preset(Control.PRESET_FULL_RECT)
		_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_marks.draw.connect(_draw_marks)
		root.add_child(_marks)
		root.move_child(_marks, 0)
		_map_btn = hud.map_button
		_follow_btn = hud.follow_button
	marks.reset(sim)
	hud.card_pressed.connect(_on_card)
	hud.orders_toggled.connect(func(on: bool):
		show_orders = on
		_count("orders_overlay_on" if on else "orders_overlay_off")
		if _marks != null:
			_marks.queue_redraw())
	hud.card_long_pressed.connect(func(u: int):
		# a long press on one of the card's bars shows what it is (the plate); anywhere else on the card, her page
		var bar: Array = hud.card_bar_at(get_viewport().get_mouse_position()) if _confirm_orders() else []
		if not bar.is_empty() and int(bar[0]) == u:
			_show_bar_plate(bar, 4.5)
		else:
			_open_book(u))
	hud.cards_reordered.connect(func(): _count("card_reorder"))
	hud.pause_pressed.connect(_pause_pressed)
	hud.speed_pressed.connect(func(): _count("speed_open"))
	hud.speed_chosen.connect(_on_speed_chosen)
	hud.menu_button_pressed.connect(_open_menu)
	hud.controls_pressed.connect(_open_controls)
	hud.book_pressed.connect(func(): _open_book())
	hud.chip_book_pressed.connect(func(): _open_book())
	hud.withdraw_all_pressed.connect(_leave_now)
	hud.menu_pressed.connect(_leave_now)
	hud.group_pressed.connect(_select_class)
	hud.deselect_pressed.connect(_deselect)
	hud.add_toggled.connect(func(on: bool): set_add_mode(on))
	hud.toggle_set.connect(_on_toggle_set)
	hud.sea_chip.connect(_on_sea_chip)
	hud.gift_pressed.connect(_gift)
	hud.undo_pressed.connect(_undo)
	hud.place_go_pressed.connect(_ghost_go)
	hud.place_cancel_pressed.connect(_ghost_clear)
	hud.group_tapped.connect(_group_select)
	hud.group_new_pressed.connect(_group_new)
	hud.group_edit.connect(_group_assign)
	hud.ready_pressed.connect(deploy_ready)
	hud.map_toggled.connect(func(_on: bool): _map_toggle())
	hud.follow_toggled.connect(func(_on: bool): _follow_toggle())
	hud.key_pressed.connect(func(): _set_key(_key_panel == null or not _key_panel.visible))
	hud.controls.closed.connect(_hold_end)
	# Event messages under the top bar.
	_msg_lbl = Kit.label("", Kit.FONT_SMALL, Color.WHITE, true)
	_msg_lbl.name = "sea_messages"
	_msg_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_msg_lbl.offset_top = hud.top_height() + 2.0
	_msg_lbl.offset_left = 190
	_msg_lbl.offset_right = -190
	_msg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_msg_lbl.add_theme_constant_override("outline_size", 5)
	root.add_child(_msg_lbl)
	# (N3b) The deck melee inset, top right.
	_inset = Control.new()
	_inset.name = "sea_deck_inset"
	_inset.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_inset.mouse_filter = Control.MOUSE_FILTER_STOP
	_inset.visible = false
	_inset.draw.connect(_draw_inset)
	_inset.gui_input.connect(_inset_input)
	root.add_child(_inset)
	# The status sentence and the hint: toasts above the bar's top (and above the Undo toast / the Go bar), never on a card or a chip.
	_info = Kit.label("", Kit.FONT_SMALL, Color.WHITE, true)
	_info.name = "sea_info"
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_info.add_theme_constant_override("outline_size", 4)
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_info)
	_hint_lbl = Kit.label("", Kit.FONT_SMALL, Color(0.85, 0.92, 1.0), true)
	_hint_lbl.name = "sea_hint"
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_hint_lbl.add_theme_constant_override("outline_size", 4)
	_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_lbl.visible = false
	root.add_child(_hint_lbl)
	_key_panel = SeaKey.KeyPanel.new(_side_col(player_side))
	_key_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_key_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var kt := hud.top_height() + 6.0
	_key_panel.offset_top = kt
	_key_panel.offset_right = -6.0
	_key_panel.offset_left = -6.0 - minf(340.0, get_viewport_rect().size.x - 12.0)
	_key_panel.offset_bottom = kt + minf(420.0, get_viewport_rect().size.y - 160.0)
	_key_panel.toggled.connect(_set_key)
	_key_panel.visible = SeaKey.load_pref()
	root.add_child(_key_panel)
	if not _key_panel.visible and not SeaKey.hinted:
		SeaKey.hinted = true
		_show_hint("Not sure what a line or a bar means? Tap the Key button, top right.")
	# The deployment bar is the land's (Start battle, the countdown, the zone's weather line); the formations sit in its row.
	var tips := {}
	for f in DEP_FORMS:
		var fh := SeaBook.order_help(str(f[1]), 0, true)
		tips[str(f[1])] = [fh["title"], fh["tip"]]
	hud.set_deploy_forms(DEP_FORMS, func(nm: String):
		for f in DEP_FORMS:
			if f[1] == nm:
				dep_form = f[2]
		_show_hint(str(SeaBook.order_help(nm, 0, true)["hint"]))
		dep_apply_form(), tips, DEP_FORMS[_dep_form_index()][1])
	_dep_panel = hud.deploy_panel
	_dep_label = hud.deploy_label
	_dep_ready_btn = hud.ready_button
	book = SeaBook.new()
	book.closed.connect(_book_closed)
	root.add_child(book)
	# The mark plate (a long press on a ship's marks, or the pointer resting on them).
	_plate = PanelContainer.new()
	_plate.name = "sea_mark_plate"
	_plate.add_theme_stylebox_override("panel", Kit.trim_box(Color(Kit.PANEL_BG, 0.97), 8.0))
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.visible = false
	root.add_child(_plate)
	_end_panel = null
	# The toasts sit under the popovers (More, a chip's options and explanation, the weather plate, the speed panel).
	var low := hud.place_bar.get_index()
	for toast in [_msg_lbl, _info, _hint_lbl]:
		root.move_child(toast, low)
	# The pages that cover the screen draw over the toasts and the plate.
	for top_node in [hud.result_panel, hud.controls]:
		root.move_child(top_node, root.get_child_count() - 1)
	root.move_child(book, root.get_child_count() - 1)
	if coop == null:
		_refresh_bar()


## The card's short name: the ship's own name, else her class and number.
func _card_short(s: int) -> String:
	var d: Dictionary = (scenario.get("units", []) as Array)[s]
	if d.has("nm"):
		return str(d["nm"])
	return "%s %d" % [ST.name_of(sim.s_type[s]), s + 1]


func _card_name(s: int) -> String:
	var d: Dictionary = (scenario.get("units", []) as Array)[s]
	var t := ST.name_of(sim.s_type[s])
	if d.has("nm"):
		return "%s (%s)" % [str(d["nm"]), t]
	return t


## The sea's status sentence, the hint and the other toasts: above the top of the bar's content (and of the Undo toast and the Go
## bar), so they never sit on a card or a chip; the hint above the sentence.
func _layout_toasts() -> void:
	var vp := get_viewport_rect().size
	var w := minf(vp.x - 16.0, 760.0)
	var y: float = hud.bar_top() - 4.0
	if hud.undo_wanted() and hud.undo_toast.visible:
		y = minf(y, hud.undo_toast.position.y - 4.0)
	if hud.place_bar.visible:
		y = minf(y, hud.place_bar.position.y - 4.0)
	for l in [_info, _hint_lbl]:
		var lb: Label = l
		if not lb.visible or lb.text == "":
			continue
		lb.custom_minimum_size.x = w
		lb.size = Vector2(w, 0)
		var h := lb.get_combined_minimum_size().y
		lb.size = Vector2(w, h)
		lb.position = Vector2((vp.x - w) * 0.5, y - h)
		y -= h + 2.0


## The HUD's refresh on change, with the land battle's cadence (battle.gd `_card_timer`: four times a second) as the ceiling
## for values that tick: the cards, the sentence, the messages and the wind rose are rebuilt when this key of their inputs
## moves (a tap's selection or armed order, the Orders overlay, the window size, the wind, the table's turn: the same
## frame) or when the timer runs out; the rest of `_refresh_hud` (layout, toasts, the ghost) runs every frame.
const HUD_SEC := 0.25
var _hud_timer := 0.0
var _hud_sig := -1
var _hud_full_n := 0       # (testing aid) how many full refreshes ran


func _hud_key() -> int:
	var vp := get_viewport_rect().size
	return hash([selection, arm, vp, show_orders, deploying(), speed_q, sim.w_from, sim.w_str, sim.ended, _msgs.size(),
		int(v3.yaw * 1000.0) if v3 != null else 0, _form_index(), _dep_form_index() if deploying() else 0])


func _hud_step(delta: float) -> void:
	_hud_timer -= delta
	var k := _hud_key()
	var full := _hud_timer <= 0.0 or k != _hud_sig
	if full:
		_hud_timer = HUD_SEC
		_hud_sig = k
		_rose.queue_redraw()
	_refresh_hud(full)


func _refresh_hud(full := true) -> void:
	if full:
		_hud_full_n += 1
		marks.update(sim)
		_hud_timer = HUD_SEC
	hud.fit_top(get_viewport_rect().size.x)
	hud.sea = sim
	_refresh_deploy()
	# The speed and pause, the land's: the button shows the speed in force (the last one while paused), the slider the same
	# (co-op: this player's open proposal).
	var shown := speed_q if speed_q > 0 else _speed_back
	var slider := shown
	var paused := speed_q == 0
	if coop != null and coop.ls != null:
		shown = int(coop.ls.speed_q)
		slider = int(coop.ls.vote_speed_q) if coop.ls.vote_speed_by == coop.me else shown
		paused = coop.ls.paused != 0
	hud.set_speed(shown, slider)
	var pt := "Play" if paused else "Pause"
	if hud.pause_button.text != pt:
		hud.pause_button.text = pt
	if full:
		var lines: Array[String] = []
		for m in _msgs:
			lines.append(str(m[0]))
		_msg_lbl.text = "\n".join(lines)
		if not _msgs.is_empty():
			_msg_lbl.add_theme_color_override("font_color", _msgs[_msgs.size() - 1][2])
		var mk := {}
		for s in sim.n_units:
			if sim.u_side[s] == player_side:
				mk[s] = marks.marks_of(sim, s)
		hud.update_ship_cards(_card_names(), mk, Callable(self, "_mine"))
		if coop != null and coop.ls != null:
			var band: bool = not coop.teammates_in(coop.me).is_empty()
			for s in sim.n_units:
				if sim.u_side[s] != player_side:
					continue
				var cmd: int = coop.ls.commander(s)
				hud.set_card_owner(s, not _mine(s), coop.player_color(cmd) if cmd >= 0 else Color(0.5, 0.5, 0.5), band)
		_info.text = _info_text()
		_info.visible = _info.text != ""
	_update_selection_marks()
	var fk := _bar_fire_key()
	if fk != _bar_fire:
		_bar_fire = fk
		_refresh_bar()
	if _hint_lbl.visible and _clock - _hint_t > HINT_SEC:
		_hint_lbl.visible = false
	if coop != null:
		_coop_hud_tick()
	# The Undo toast (six seconds after an order) and the Go bar's place.
	var due := _clock < _undo_until and not _undo_stack.is_empty() and interactive and not deploying()
	if due != hud.undo_wanted() or (due and hud.undo_toast_label.text != _undo_text()):
		hud.set_undo_toast(due, _undo_text() if due else "")
	if _ghost_on or hud.undo_wanted():
		var anchor := world_to_screen(_ghost_pt) if _ghost_on else Vector2.ZERO
		var avoid := PackedVector2Array()
		if _ghost_on:
			for g in _ghost_slots():
				avoid.append(world_to_screen(g))
		hud.layout_floaters(anchor, avoid)
	_plate_tick()
	_layout_toasts()


var _card_names_cache := {}
func _card_names() -> Dictionary:
	if _card_names_cache.size() != sim.n_units:
		for s in sim.n_units:
			_card_names_cache[s] = _card_short(s)
	return _card_names_cache


func _bar_fire_key() -> int:
	var k := 0
	for s in selection:
		if s < 0 or s >= sim.n_units:
			continue
		k = k * 4 + (1 if sim.s_burn[s] > 0 and sim.u_state[s] == SeaSim.S_SAIL else 0) + (2 if sim.s_douse[s] != 0 else 0)
		k &= 0x3FFFFFFF
	return k


## The selection to the HUD: the cards' brackets and the command bar's chips (rebuilt when the selection changes).
func _refresh_bar() -> void:
	if hud == null:
		return
	var mine: Array[int] = selected_live()
	if _ghost_on and mine != _ghost_ships:
		_ghost_clear()
	var d := {"sel": mine, "orders": interactive}
	if not mine.is_empty():
		var s0 := mine[0]
		var mixed := {}
		var guns := false
		var burning := false
		var dousing := false
		var fires := false
		for s in mine:
			if sim.s_sail[s] != sim.s_sail[s0]:
				mixed["sail"] = true
			if sim.s_shot[s] != sim.s_shot[s0]:
				mixed["shot"] = true
			if (sim.s_fire[s] != 0) != (sim.s_fire[s0] != 0):
				mixed["atwill"] = true
			guns = guns or (ST.stat(sim.s_type[s], "guns") > 0 and not ST.is_galley(sim.s_type[s]))
			if sim.s_burn[s] > 0 and not ST.is_fire(sim.s_type[s]):
				burning = true
				dousing = dousing or sim.s_douse[s] != 0
			if ST.is_fire(sim.s_type[s]) and sim.s_lit[s] < 0:
				fires = true
		d["type"] = sim.s_type[s0]
		d["galley"] = ST.is_galley(sim.s_type[s0])
		d["sail"] = sim.s_sail[s0]
		d["shot"] = sim.s_shot[s0]
		d["fire"] = 1 if sim.s_fire[s0] != 0 else 0
		d["form"] = _form_index()
		d["board"] = arm == "board"
		d["burning"] = burning
		d["dousing"] = dousing
		d["fireship"] = fires
		d["guns"] = guns
		d["gift"] = not _gift_targets().is_empty()
		d["mixed"] = mixed
	hud.set_sea_selection(d, Callable(self, "_chip_ok"))
	hud.set_control_groups(_groups)
	_update_selection_marks()


func _chip_ok(key: String, u: int) -> bool:
	match key:
		"shot":
			return ST.stat(sim.s_type[u], "guns") > 0 and not ST.is_galley(sim.s_type[u])
		"douse":
			return sim.s_burn[u] > 0
		"light":
			return ST.is_fire(sim.s_type[u])
	return true


## The Add button's lit state follows add mode.
func _update_selection_marks() -> void:
	if hud.add_button.button_pressed != add_mode:
		hud.add_button.set_pressed_no_signal(add_mode)


## The 3 s hint (a toast above the bar's top).
func _show_hint(text: String) -> void:
	_hint_lbl.text = text
	_hint_lbl.visible = true
	_hint_t = _clock


## The deployment bar (the land's): the countdown and who is ready, Start battle (co-op: Ready); the orders chips come back when it ends.
func _refresh_deploy() -> void:
	var on := deploying() and interactive
	hud.sea_deploying = on
	if not on:
		if _dep_was:
			_dep_was = false
			hud.set_deploy("", "", false)
			_refresh_bar()
		return
	_dep_was = true
	var secs: int = sim.deploy_secs_left()
	var text := "Deployment: waiting for every player" if secs < 0 else "Deployment  %d:%02d" % [secs / 60, secs % 60]
	var btn := "Start battle"
	var btn_on := true
	if coop != null and coop.ls != null:
		var me_ready := false
		var parts: Array[String] = []
		for pl in coop.ls.active_players():
			var r: bool = (sim.dep_ready & (1 << pl)) != 0
			if pl == coop.me:
				me_ready = r
			elif r:
				parts.append("%s is ready" % coop.player_name(pl))
			else:
				parts.append("waiting for %s" % coop.player_name(pl))
		text += "   " + ", ".join(parts) if not parts.is_empty() else ""
		btn = "Ready: waiting" if me_ready else "Ready"
		btn_on = not me_ready and coop.can_issue()
	else:
		var pend := false
		for o in sim.pending_orders:
			if int(o["type"]) == SeaSim.O_READY:
				pend = true
		btn_on = not pend
	if hud.deploy_label.text != text or hud.ready_button.text != btn or hud.ready_button.disabled == btn_on:
		hud.set_deploy(text, btn, btn_on)
	hud.deploy_panel.visible = true


## The result card: Victory / Defeat over a table of every ship (crew, lost, hull left and lost, kills, fate), Close and Continue.
func _show_end() -> void:
	_end_shown = true
	var won := sim.winner == player_side
	var names := {}
	for s in sim.n_units:
		names[s] = _card_short(s)
	hud.show_sea_result(sim.result(), "Victory" if won else "Defeat", player_side, names, side_names)
	hud.result_title.add_theme_color_override("font_color", Kit.COL_GOOD if won else Kit.COL_BAD)
	hud.result_menu_button.text = "Continue"
	_cont_btn = hud.result_menu_button
	if coop != null and coop.ls != null and coop.final_frame < 0:
		_cont_btn.disabled = true  # (live co-op: the result is complete at the final frame)
		_cont_btn.text = "Finishing..."
	_end_panel = hud.result_panel
	AudioFx.play("horn_victory" if won else "horn_defeat", 0.9, 0.0, "horn")


func _leave_now() -> void:
	exit_requested.emit()


## The Key panel open or closed (remembered in settings).
func _set_key(on: bool) -> void:
	_key_panel.visible = on
	SeaKey.save_pref(on)
	_count("key_open" if on else "key_close")


## The Menu's Key entry.
func menu_key() -> void:
	_set_key(true)


# -------------------------------------------------- pause, speed, menu ---

## The solo battle waits while the book, the menu or the Keys page is open; a co-op battle runs on.
func _hold_begin() -> void:
	if coop == null and speed_q != 0 and _menu_resume < 0:
		_menu_resume = speed_q
		speed_q = 0


func _hold_end() -> void:
	if _menu_resume > 0 and speed_q == 0 and (menu == null or not menu.visible) and not hud.controls.visible:
		speed_q = _menu_resume
	if (menu == null or not menu.visible) and not hud.controls.visible:
		_menu_resume = -1


func _open_menu() -> void:
	_count("menu_open")
	if menu == null:
		menu = BattleMenu.new(self, title_text, CData.pack)
		menu.closed.connect(_hold_end)
		hud.add_child(menu)
		hud.add_ui_control(menu)
	if not menu.visible:
		_hold_begin()
	menu.open()
	_ghost_clear()
	_close_plate()


func _open_controls() -> void:
	_count("controls_open")
	if not hud.controls.visible:
		_hold_begin()
	hud.controls.open()
	_ghost_clear()


func _pause_pressed() -> void:
	_count("pause_toggle")
	_on_speed(0 if speed_q != 0 or coop != null else _speed_back)


## The slider moved (final: released). Solo it applies at once; co-op the release is a speed vote.
func _on_speed_chosen(q: int, final: bool) -> void:
	if final:
		_count("speed_change")
	if coop != null:
		if final:
			_on_speed(q)
		return
	if q != speed_q:
		speed_q = clampi(q, 2, 16)
		_speed_back = speed_q


## + / -: the next labelled speed (Hud.SPEED_QS) up or down.
func _step_speed(dir: int) -> void:
	var cur := speed_q if speed_q > 0 else _speed_back
	if coop != null:
		if coop.ls == null:
			return
		cur = int(coop.ls.vote_speed_q) if coop.ls.vote_speed_by == coop.me else int(coop.ls.speed_q)
	var qs: Array = SeaHud.SPEED_QS.duplicate()
	if dir < 0:
		qs.reverse()
	var next := cur
	for q in qs:
		if (dir > 0 and int(q) > cur) or (dir < 0 and int(q) < cur):
			next = int(q)
			break
	_on_speed(next)


# ------------------------------------------------------ selection, groups ---

func _on_card(s: int) -> void:
	if sim.u_state[s] != SeaSim.S_SAIL:
		_refresh_bar()
		return
	if not _mine(s):
		_not_mine_hint(s)
		_refresh_bar()
		return
	var addh := add_mode or hud.card_mod_add or _shift_held() or _ctrl_held()
	hud.card_mod_add = false
	var dbl := _last_card == s and _clock - _last_card_t < DOUBLE_TAP * 2.0
	_last_card = s
	_last_card_t = _clock
	if addh:
		toggle_ship(s)
		_last_card = -1
	elif dbl:
		# A double tap takes the fleet; when the fleet is already the selection, it centres on her (follows her in 3D).
		var fleet := _fleet_ships()
		if _same_set(fleet, selection):
			_center_on_ship(s, true)
		else:
			selection = fleet
			arm = ""
		_refresh_bar()
	else:
		selection = [s]
		arm = ""
		_refresh_bar()


## The group capsule: All, or one class of ship (in the card strip's order).
func _select_class(kind: String) -> void:
	var ships: Array[int] = []
	for s in hud.display_order():
		if sim.u_side[s] != player_side or sim.u_state[s] != SeaSim.S_SAIL or not _mine(s):
			continue
		if kind == "all" or SeaHud.class_of(sim.s_type[s]) == kind:
			ships.append(s)
	if ships.is_empty():
		return
	selection = ships
	arm = ""
	_count("group_" + kind)
	_refresh_bar()


func _deselect() -> void:
	selection.clear()
	arm = ""
	set_add_mode(false)
	_ghost_clear()
	_refresh_bar()


func _group_live(n: int) -> Array[int]:
	var out: Array[int] = []
	for s in (_groups.get(n, []) as Array):
		if sim.u_side[s] == player_side and sim.u_state[s] == SeaSim.S_SAIL and _mine(int(s)):
			out.append(int(s))
	return out


## A control group's chip or digit: select it; the same again within 0.4 s centres the camera on it.
func _group_select(n: int) -> void:
	var live := _group_live(n)
	if live.is_empty():
		return
	if _grp_last == n and _clock - _grp_last_t < 0.4:
		_center_on_ship(live[0], false)
	selection = live
	arm = ""
	_grp_last = n
	_grp_last_t = _clock
	_count("group_select")
	_refresh_bar()


func _group_new() -> void:
	var live := selected_live()
	if live.is_empty():
		return
	for n in range(1, SeaHud.GROUP_MAX + 1):
		if not _groups.has(n):
			_groups[n] = live.duplicate()
			_show_hint("Group %d: %d ship%s." % [n, live.size(), "" if live.size() == 1 else "s"])
			break
	_refresh_bar()


func _group_assign(n: int, mode: String) -> void:
	var live := selected_live()
	match mode:
		"set":
			if live.is_empty():
				return
			_groups[n] = live.duplicate()
		"add":
			var cur: Array = (_groups.get(n, []) as Array).duplicate()
			for s in live:
				if not cur.has(s):
					cur.append(s)
			if cur.is_empty():
				return
			_groups[n] = cur
		"clear":
			_groups.erase(n)
	_count("group_" + mode)
	_refresh_bar()


# ------------------------------------------------------------ the orders ---

## What the order's batch undoes: each selected ship's orders as they were.
func _undo_begin(label: String) -> void:
	var snap := {}
	for s in selected_live():
		snap[s] = {"mode": sim.s_mode[s], "tx": sim.s_tx[s], "ty": sim.s_ty[s], "tgt": sim.s_tgt[s], "sail": sim.s_sail[s],
			"shot": sim.s_shot[s], "fire": sim.s_fire[s], "douse": sim.s_douse[s]}
	if snap.is_empty():
		return
	_undo_stack.append({"label": label, "ships": snap})
	while _undo_stack.size() > 5:
		_undo_stack.pop_front()
	_undo_until = _clock + 6.0


var _undo_until := -1.0

func _undo_text() -> String:
	if _undo_stack.is_empty():
		return ""
	var b: Dictionary = _undo_stack.back()
	var n: int = (b["ships"] as Dictionary).size()
	return "%s: %d ship%s" % [b["label"], n, "" if n == 1 else "s"]


## Undo: the last batch's ships go back to the orders they had (sail setting, shot, fire, then the course or the target).
func _undo() -> void:
	if _undo_stack.is_empty() or not interactive or deploying() or sim.decided_tick >= 0:
		return
	var b: Dictionary = _undo_stack.pop_back()
	var snaps: Dictionary = b["ships"]
	var ids: Array = snaps.keys()
	ids.sort()
	for s in ids:
		if sim.u_state[s] != SeaSim.S_SAIL or not _mine(int(s)):
			continue
		var sn: Dictionary = snaps[s]
		var base := {"tick": sim.tick, "unit": s}
		if sim.s_sail[s] != int(sn["sail"]):
			order(base.merged({"type": SeaSim.O_SAILS, "on": int(sn["sail"])}))
		if sim.s_shot[s] != int(sn["shot"]):
			order(base.merged({"type": SeaSim.O_SHOT, "on": int(sn["shot"])}))
		if (sim.s_fire[s] != 0) != (int(sn["fire"]) != 0):
			order(base.merged({"type": SeaSim.O_FIRE, "on": 1 if int(sn["fire"]) != 0 else 0}))
		if (sim.s_douse[s] != 0) != (int(sn["douse"]) != 0):
			order(base.merged({"type": SeaSim.O_DOUSE, "on": 1 if int(sn["douse"]) != 0 else 0}))
		match int(sn["mode"]):
			SeaSim.M_GOTO:
				order(base.merged({"type": SeaSim.O_SAIL, "x": int(sn["tx"]) / 1024, "y": int(sn["ty"]) / 1024}))
			SeaSim.M_ENGAGE:
				order(base.merged({"type": SeaSim.O_TARGET, "target": int(sn["tgt"])}))
			SeaSim.M_BOARD:
				order(base.merged({"type": SeaSim.O_BOARD, "target": int(sn["tgt"])}))
			SeaSim.M_FLEE:
				order(base.merged({"type": SeaSim.O_FLEE}))
			SeaSim.M_FREE, SeaSim.M_HEAD:
				order(base.merged({"type": SeaSim.O_HOLD}))
	_count("undo")
	_undo_until = _clock + 6.0 if not _undo_stack.is_empty() else -1.0
	AudioFx.click()
	get_tree().create_timer(0.15).timeout.connect(_refresh_bar)


## A row of a chip with choices: the sail setting, the shot, fire at will, the formation.
func _on_toggle_set(key: String, value: int) -> void:
	match key:
		"sail":
			_orders_all(SeaSim.O_SAILS, {"on": value})
			_show_hint(str(SeaBook.order_help(["sea_stop", "sea_battle_sail", "sea_full"][clampi(value, 0, 2)], _first_type(), true)["hint"]))
		"shot":
			_orders_all(SeaSim.O_SHOT, {"on": value})
			_show_hint(str(SeaBook.order_help(["sea_round", "sea_chain", "sea_grape"][clampi(value, 0, 2)], _first_type(), true)["hint"]))
		"atwill":
			_orders_all(SeaSim.O_FIRE, {"on": value})
			_show_hint(str(SeaBook.order_help("sea_fire", _first_type(), value != 0)["hint"]))
		"form":
			formation = str(FORMS[clampi(value, 0, 2)][2])
			_show_hint(str(SeaBook.order_help(str(FORMS[clampi(value, 0, 2)][1]), _first_type(), true)["hint"]))
			_count("formation")
			_refresh_bar()


func _first_type() -> int:
	var l := selected_live()
	return sim.s_type[l[0]] if not l.is_empty() else 0


## A single-action chip: Board (arms the next tap on an enemy), Hold, Flee, Douse, Light her.
func _on_sea_chip(key: String) -> void:
	var live := selected_live()
	if live.is_empty():
		return
	var ty0: int = sim.s_type[live[0]]
	match key:
		"board":
			arm = "" if arm == "board" else "board"
			_refresh_bar()
		"hold":
			_orders_all(SeaSim.O_HOLD, {})
		"flee":
			_orders_all(SeaSim.O_FLEE, {})
		"douse":
			var dousing := false
			for s in live:
				if sim.s_burn[s] > 0 and sim.s_douse[s] != 0:
					dousing = true
			if not dousing:
				_count("douse")
			_orders_all(SeaSim.O_DOUSE, {"on": 0 if dousing else 1})
		"light":
			_orders_all(SeaSim.O_LIGHT, {})
	var h := SeaBook.order_help("sea_" + key, ty0, true)
	if str(h["hint"]) != "":
		_show_hint(str(h["hint"]))


# ------------------------------------------------------------- the Go bar ---

func _confirm_orders() -> bool:
	return test_touch or UiScale.is_touch()


## Touch: a tap on the water places a ghost of the ships at their places in the chosen formation; Go sends the order.
func _ghost_set(w: Vector2) -> void:
	var mine := selected_live()
	if mine.is_empty():
		return
	_ghost_on = true
	_ghost_pt = w
	_ghost_ships = mine
	hud.set_place_bar(true, false, false, false)
	_count("ghost_set")
	_show_hint("The ghost shows where they will sail. Go sends it; tap the sea again to move it.")
	AudioFx.click()


func _ghost_slots() -> PackedVector2Array:
	if not _ghost_on:
		return PackedVector2Array()
	return formation_slots(_ghost_ships, _ghost_pt, formation)


func _ghost_clear() -> void:
	if _ghost_on:
		_ghost_on = false
		_ghost_ships = []
	if hud != null and hud.place_bar != null and hud.place_bar.visible:
		hud.set_place_bar(false)


func _ghost_go() -> void:
	if not _ghost_on:
		return
	var w := _ghost_pt
	var mine := selected_live()
	_ghost_clear()
	if mine.is_empty():
		return
	_count("ghost_go")
	_sail_to(w, mine)


## Sail there: several ships take the chosen formation (each its own course order to its slot).
func _sail_to(w: Vector2, mine: Array[int]) -> void:
	_undo_begin("Sail")
	var plan := formation_plan(mine, w, formation)
	var slots: PackedVector2Array = plan[0]
	var ranks: PackedInt32Array = plan[1]
	for i in mine.size():
		var g := slots[i]
		order({"tick": sim.tick, "type": SeaSim.O_SAIL, "unit": mine[i], "x": int(g.x), "y": int(g.y)})
		if mine.size() > 1:
			_form_rec[mine[i]] = {"kind": formation, "rank": ranks[i], "n": mine.size(), "x": int(g.x), "y": int(g.y)}
		else:
			_form_rec.erase(mine[i])
	if mine.size() > 1:
		_show_hint("%d ships: %s." % [mine.size(), str(FORMS[_form_index()][0]).to_lower()])
	AudioFx.play("order_ok", 0.6, 0.0, "ui")
	get_tree().create_timer(0.15).timeout.connect(_refresh_bar)


## (2D) The ghost: a ring and a heading tick at each place, a dashed line from the ship.
func _draw_ghost_2d(lw: float) -> void:
	var slots := _ghost_slots()
	for i in mini(slots.size(), _ghost_ships.size()):
		var s := _ghost_ships[i]
		var from := _pos(s)
		var to := slots[i]
		var r := float(ST.stat(sim.s_type[s], "len")) * VIS * 0.5
		_dashed(from, to, Color(1, 0.92, 0.6, 0.6), 1.5 * lw, 10.0 * lw)
		_ships.draw_arc(to, r, 0, TAU, 28, Color(1, 0.92, 0.6, 0.95), 2.0 * lw + 0.6, true)
		var d := (to - from).normalized() if to.distance_to(from) > 1.0 else Vector2(1, 0)
		_ships.draw_line(to, to + d * r * 1.35, Color(1, 0.92, 0.6, 0.95), 2.0 * lw + 0.6)


## (3D) The same on the HUD from projected points.
func _draw_ghost_3d() -> void:
	var slots := _ghost_slots()
	for i in mini(slots.size(), _ghost_ships.size()):
		var s := _ghost_ships[i]
		var a := v3.project(_pos(s), 0.0)
		var b := v3.project(slots[i], 0.0)
		var d := (b - a)
		var n := maxi(int(d.length() / 14.0), 1)
		for k in n:
			if k % 2 == 0:
				_marks.draw_line(a + d * (float(k) / n), a + d * (float(k + 1) / n), Color(1, 0.92, 0.6, 0.6), 1.5)
		var ppm := v3.vp_size().y / v3.size
		var r := maxf(float(ST.stat(sim.s_type[s], "len")) * VIS * 0.5 * ppm, 12.0)
		_marks.draw_arc(b, r, 0, TAU, 28, Color(1, 0.92, 0.6, 0.95), 2.5, true)
		var hd := d.normalized() if d.length() > 1.0 else Vector2(1, 0)
		_marks.draw_line(b, b + hd * r * 1.4, Color(1, 0.92, 0.6, 0.95), 2.5)


# --------------------------------------------------------- the mark plate ---

## The ship whose mark row is under the screen point `p` (-1 none): the row sits above her hull.
func _mark_at(p: Vector2) -> int:
	var best := -1
	var bd := 1e9
	for s in sim.n_units:
		var ms := marks.marks_of(sim, s)
		if ms.is_empty():
			continue
		var c := _mark_row_pos(s)
		var hw := (ms.size() * MARK_D + (ms.size() - 1) * 2.0) * 0.5 + 8.0
		var off := p - c
		if absf(off.x) <= hw and absf(off.y) <= MARK_D * 0.5 + 8.0:
			var d := off.length_squared()
			if d < bd:
				bd = d
				best = s
	return best


const MARK_D := 13.0

## Where the middle of ship s's mark row is on the screen.
func _mark_row_pos(s: int) -> Vector2:
	var ln := float(ST.stat(sim.s_type[s], "len")) * VIS
	if v3 != null:
		var top := v3.project(_pos(s), ln * 0.46 + 4.0)
		return top + Vector2(0.0, -25.0 - 3.0 - MARK_D * 0.5)
	return world_to_screen(_pos(s) + Vector2(0, -(ln * 0.5 + 6.0))) + Vector2(0, -MARK_D * 0.5 - 2.0)


func _show_plate(s: int, secs: float) -> void:
	_plate_ship = s
	_plate_until = _clock + secs if secs > 0.0 else 1e12
	_fill_plate()


## The plate for one bar of a card (a long press, or the pointer's rest): the bar's own line, with its numbers.
func _show_bar_plate(bar: Array, secs: float) -> void:
	_plate_bar = bar
	_show_plate(int(bar[0]), secs)
	_count("bar_plate")


func _plate_lines() -> Array:
	if _plate_ship < 0:
		return []
	if not _plate_bar.is_empty():
		return [SeaMarks.bar_line(sim, _plate_ship, str(_plate_bar[1]), int(_plate_bar[2]))]
	return marks.lines_of(sim, _plate_ship)


func _plate_anchor() -> Vector2:
	if not _plate_bar.is_empty():
		var rc: Rect2 = _plate_bar[3]
		return Vector2(rc.position.x + rc.size.x * 0.5, rc.position.y + 12.0)
	return _mark_row_pos(_plate_ship)


func _close_plate() -> void:
	_plate_bar = []
	_plate_ship = -1
	if _plate != null:
		_plate.visible = false


func _fill_plate() -> void:
	if _plate == null:
		return
	for k in _plate.get_children():
		_plate.remove_child(k)
		k.queue_free()
	var lines := _plate_lines()
	if lines.is_empty():
		_plate.visible = false
		return
	var v := Kit.vbox(4)
	var t := Kit.label(_card_short(_plate_ship), Kit.FONT_SMALL + 1, Kit.COL_GOLD)
	t.name = "sea_plate_title"
	v.add_child(t)
	var i := 0
	for l in lines:
		var lb := Kit.label(str(l), Kit.FONT_SMALL, Kit.COL_BONE, true)
		lb.name = "sea_plate_line_%d" % i
		lb.custom_minimum_size.x = minf(300.0, get_viewport_rect().size.x - 40.0)
		v.add_child(lb)
		i += 1
	_plate.add_child(v)
	_plate.visible = true
	_place_plate()


func _place_plate() -> void:
	if _plate == null or not _plate.visible or _plate_ship < 0:
		return
	_plate.reset_size()
	var sz := _plate.get_combined_minimum_size()
	var vp := get_viewport_rect().size
	var at := _plate_anchor()
	_plate.size = sz
	_plate.position = Vector2(clampf(at.x - sz.x * 0.5, 6.0, maxf(vp.x - sz.x - 6.0, 6.0)), clampf(at.y - sz.y - 12.0, 6.0, maxf(vp.y - sz.y - 6.0, 6.0)))


## Each frame: the plate follows its ship and goes when its time is out or her marks are gone; the desktop pointer's rest on a
## mark row (or a card's mark) shows it too.
func _plate_tick() -> void:
	if _plate_ship >= 0:
		if _clock > _plate_until or (_plate_bar.is_empty() and marks.marks_of(sim, _plate_ship).is_empty()):
			if _mh_cand != _plate_ship and _bh_cand.is_empty():
				_close_plate()
		else:
			if _plate_ship >= 0:
				_fill_plate_if_changed()
			_place_plate()
	if not UiScale.is_touch():
		var cand := _mh_cand
		if not _bh_cand.is_empty():
			if _clock - _bh_since >= 0.4 and (_plate_bar.is_empty() or _plate_bar[0] != _bh_cand[0] or _plate_bar[1] != _bh_cand[1] or _plate_bar[2] != _bh_cand[2]):
				_show_bar_plate(_bh_cand, 0.0)
		elif cand >= 0 and _clock - _mh_since >= 0.4 and (_plate_ship != cand or not _plate_bar.is_empty()):
			_plate_bar = []
			_show_plate(cand, 0.0)
		elif cand < 0 and _plate_until > 1e11:
			_close_plate()


var _plate_text := ""
func _fill_plate_if_changed() -> void:
	var t := str(_plate_lines())
	if t != _plate_text:
		_plate_text = t
		_fill_plate()


## Desktop hover: the pointer resting on a ship's mark row or on a mark of her card.
func _mark_hover_update(pos: Vector2) -> void:
	var cand := -1
	if not _dragging and not _boxing and _touch.is_empty():
		cand = hud.card_mark_unit_at(pos)
		if cand < 0 and not hud.is_over_ui(pos):
			cand = _mark_at(pos)
	if cand != _mh_cand:
		_mh_cand = cand
		_mh_since = _clock
	var bc: Array = []
	if not _dragging and not _boxing and _touch.is_empty():
		bc = hud.card_bar_at(pos)
	if bc.size() > 0 and _bh_cand.size() > 0 and bc[0] == _bh_cand[0] and bc[1] == _bh_cand[1] and bc[2] == _bh_cand[2]:
		_bh_cand = bc
	elif bc != _bh_cand:
		_bh_cand = bc
		_bh_since = _clock


# ------------------------------------------------------------------ input ---

func _frame_fleet() -> void:
	if v3 != null:
		v3.open()
		return
	var vp := get_viewport_rect().size
	var fit := minf(vp.x / sim.field_w, vp.y / sim.field_h)
	camera.zoom = Vector2.ONE * clampf(fit * 1.6, ZOOM_MIN, ZOOM_MAX)
	var c := Vector2.ZERO
	var n := 0
	for s in sim.n_units:
		c += _pos(s)
		n += 1
	camera.position = c / maxi(n, 1)
	_clamp_cam()


func _clamp_cam() -> void:
	if v3 != null:
		v3.clamp_target()
		v3.sync_camera()
		return
	var m := 300.0
	camera.position = camera.position.clamp(Vector2(-m, -m), Vector2(sim.field_w + m, sim.field_h + m))


func _world(screen: Vector2) -> Vector2:
	if v3 != null:
		return v3.world_at(screen)
	return get_canvas_transform().affine_inverse() * screen


## A sea point (metres) -> the screen point (either view; `h` a height in metres, 3D only).
func world_to_screen(p: Vector2, h := 0.0) -> Vector2:
	if v3 != null:
		return v3.project(p, h)
	return get_canvas_transform() * p


## What the HUD covers (pixels from the screen's left, top, right, bottom edges): the ship cards, the top bar, the orders bar.
func hud_insets() -> Vector4:
	var vp := get_viewport_rect().size
	return Vector4(144.0, 66.0, 8.0, 104.0 if vp.x >= 900.0 else 120.0)


func _cam_center() -> Vector2:
	if v3 != null:
		return v3.target
	return camera.get_screen_center_position()


func _zoom_at(screen: Vector2, f: float) -> void:
	if v3 != null:
		v3.zoom_at(screen, f)
		return
	var before := _world(screen)
	camera.zoom = Vector2.ONE * clampf(camera.zoom.x * f, ZOOM_MIN, ZOOM_MAX)
	camera.force_update_scroll()
	var after := _world(screen)
	camera.position += before - after
	_clamp_cam()


## Drag the view by a screen delta (the sea follows the finger).
func _pan_px(d: Vector2) -> void:
	if v3 != null:
		v3.pan_px(d)
		return
	camera.position -= d / camera.zoom.x
	_clamp_cam()


## Centre the view on a ship (a tap on the deck inset; 2D: also a double tap on her card). 3D: a double tap on her card follows her.
func _center_on_ship(s: int, follow_her := false) -> void:
	if v3 != null:
		if follow_her:
			v3.set_follow(s)
		else:
			v3.follow = -1
			v3.center_on(_pos(s))
		return
	camera.position = _pos(s)
	_clamp_cam()


# --------------------------------------------------------- the 3D camera's gestures (as the land battle's: ui.md "The 3D camera") ---

func _v3_turn(dyaw: float, dtilt: float, pivot: Vector2) -> void:
	v3.turn(dyaw, dtilt, pivot)
	_sync_chits()


func _v3_drag_turn(dyaw: float, dtilt: float, pivot: Vector2) -> void:
	_turning = true
	_v3_turn(dyaw, dtilt, pivot)


## Held keys (Q / E turn, Home / End tilt), the two-finger twist (no inertia), every frame.
func _v3_process(delta: float) -> void:
	_v3_twist_step()
	var c := get_viewport_rect().size * 0.5
	var turn := 0.0
	var tilt := 0.0
	if not book.visible:
		if Controls.held("group_rotate_left"):
			turn += V3_KEY_TURN * delta
		if Controls.held("group_rotate_right"):
			turn -= V3_KEY_TURN * delta
		if Controls.held("camera_tilt_up"):
			tilt += V3_KEY_TILT * delta
		if Controls.held("camera_tilt_down"):
			tilt -= V3_KEY_TILT * delta
	if turn != 0.0 or tilt != 0.0:
		_v3_turn(turn, tilt, c)
	_sync_chits()


## The twist of two fingers, once a frame, turning about their midpoint past the dead zone (so a pinch or a pan does not turn).
func _v3_twist_step() -> void:
	if _touch.size() != 2:
		_twist_prev = 1e9
		return
	var ps: Array = _touch.values()
	var ang := ((ps[1] as Vector2) - (ps[0] as Vector2)).angle()
	if _twist_prev > 1e8:
		_twist_prev = ang
		return
	var da := wrapf(ang - _twist_prev, -PI, PI)
	_twist_prev = ang
	if not _twist_on:
		_twist_acc += da
		if absf(_twist_acc) <= V3_TWIST_DEAD:
			return
		_twist_on = true
		da = _twist_acc   # (the dead zone's turn is not lost)
	if da != 0.0:
		_v3_drag_turn(da, 0.0, ((ps[0] as Vector2) + (ps[1] as Vector2)) * 0.5)


## Three fingers with nothing selected: their centroid across turns the table, up and down tilts it, about the screen's centre.
func _v3_three() -> void:
	var c := Vector2.ZERO
	for k in _touch:
		c += _touch[k]
	c /= float(_touch.size())
	if _c3.x > -1e8:
		var d := c - _c3
		_v3_drag_turn(-d.x * deg_to_rad(0.3), d.y * 0.25, get_viewport_rect().size * 0.5)
	_c3 = c


func _map_toggle() -> void:
	if v3 == null:
		return
	v3.map_set(not v3.map_view)
	_sync_chits()


func _follow_toggle() -> void:
	if v3 == null:
		return
	if v3.follow >= 0:
		v3.follow = -1
	elif not selection.is_empty():
		v3.set_follow(selection[0])
	_sync_chits()


func _sync_chits() -> void:
	if _map_btn != null and v3 != null:
		_map_btn.set_pressed_no_signal(v3.map_view)
	if _follow_btn != null and v3 != null:
		_follow_btn.set_pressed_no_signal(v3.follow >= 0)


## (3D) The health and crew bars over each ship and the selection box, on the HUD from projected points.
func _draw_marks() -> void:
	if v3 == null:
		return
	if deploying():
		_draw_zones_3d()
	if _ghost_on:
		_draw_ghost_3d()
	if show_orders:
		_draw_order_labels_3d()
	var ppm := v3.vp_size().y / v3.size
	var mt := Time.get_ticks_msec() / 1000.0
	for s in sim.n_units:
		var ms := marks.marks_of(sim, s)
		if not ms.is_empty():
			var mc := _mark_row_pos(s)
			var mx := mc.x - ((ms.size() * MARK_D + (ms.size() - 1) * 2.0) * 0.5) + MARK_D * 0.5
			for m in ms:
				StatusMarks.draw_mark(_marks, str(m), Vector2(mx, mc.y), MARK_D, mt)
				mx += MARK_D + 2.0
	_draw_bars_3d(ppm)
	if _boxing:
		var r2 := Rect2(_box_a, _box_b - _box_a).abs()
		_marks.draw_rect(r2, Color(1, 1, 1, 0.12))
		_marks.draw_rect(r2, Color(1, 1, 1, 0.8), false, 1.5)


const BAR_H := 6.0              # the hull bar's height over a ship, HUD px (>= 5 on a phone), with a 1 px keyline round it
const BAR_CREW_H := 4.5         # the crew bar's
const BAR_GLYPH := 11.0         # the glyphs at the bars' left ends
const BAR_FAR_PX := 40.0        # an enemy ship shorter than this on the screen, not picked, shows her hull bar only
var bar_log: Array = []         # [ship, kind, Rect2 of the bar, Rect2 of its glyph's box] of the last frame (the tests read it)


## Where ship s's bar strip sits: [the hull bar's rect, the screen length of the ship]. The strip stands on the ship's top point (her flag
## is above it): the hull bar 20 px over it, the crew bar's middle 6 px over it.
func _bar_geom(s: int, ppm: float) -> Array:
	var len_m := float(ST.stat(sim.s_type[s], "len"))
	var ln := len_m * VIS * ppm
	var bw := maxf(ln, 30.0)
	var top := v3.project(_pos(s), len_m * VIS * 0.46 + 4.0)
	return [Rect2(top.x - bw * 0.5, top.y - 20.0, bw, BAR_H), ln]


## (3D) The hull and crew bars over each ship, each with its glyph at the left end (game/sea_marks.gd): picked ships first, then ours, then
## the enemy's. Crowding rule: a block that would land on one already drawn, and an enemy ship that is short on the screen and not picked,
## show the hull bar only (the crew's is the one that goes).
func _draw_bars_3d(ppm: float) -> void:
	bar_log = []
	var prio: Array = []
	for s in sim.n_units:
		if sim.u_state[s] == SeaSim.S_SAIL:
			prio.append([0 if selection.has(s) else (1 if sim.u_side[s] == player_side else 2), s])
	prio.sort_custom(func(x, y): return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]))
	var taken: Array = []
	for o in prio:
		var s: int = o[1]
		var g := _bar_geom(s, ppm)
		var hr: Rect2 = g[0]
		var picked: bool = o[0] == 0
		var full := true
		if o[0] == 2 and not picked and float(g[1]) < BAR_FAR_PX:
			full = false
		var blk := Rect2(hr.position + Vector2(-19.0, -5.0), Vector2(hr.size.x + 20.0, 25.0))
		if full:
			for t in taken:
				if blk.intersects(t):
					full = false
					break
		taken.append(blk if full else Rect2(blk.position, Vector2(blk.size.x, 12.0)))
		var hp := float(sim.s_hull[s]) / maxi(sim.s_hull0[s], 1)
		var cp := float(sim.s_crew[s]) / maxi(sim.s_crew0[s], 1)
		_marks.draw_rect(Rect2(hr.position + Vector2(-17.0, -1.0), Vector2(2.5, 13.0 if full else 8.0)), Color(0.04, 0.03, 0.02, 0.9))
		_marks.draw_rect(Rect2(hr.position + Vector2(-16.5, -0.5), Vector2(1.5, 12.0 if full else 7.0)), _side_col(sim.u_side[s]))
		SeaMarks.draw_bar(_marks, hr, hp, SeaMarks.bar_col("hull", hp))
		var gc := hr.position + Vector2(-8.0, BAR_H * 0.5)
		SeaMarks.draw_glyph(_marks, "hull", gc, BAR_GLYPH, SeaMarks.bar_col("hull", hp))
		bar_log.append([s, "hull", hr, Rect2(gc - Vector2.ONE * BAR_GLYPH * 0.5, Vector2.ONE * BAR_GLYPH)])
		if full:
			var cr := Rect2(hr.position + Vector2(0, 11.75), Vector2(hr.size.x, BAR_CREW_H))
			SeaMarks.draw_bar(_marks, cr, cp, SeaMarks.COL_CREW)
			var cc := cr.position + Vector2(-8.0, BAR_CREW_H * 0.5)
			SeaMarks.draw_glyph(_marks, "crew", cc, BAR_GLYPH, SeaMarks.COL_CREW)
			bar_log.append([s, "crew", cr, Rect2(cc - Vector2.ONE * BAR_GLYPH * 0.5, Vector2.ONE * BAR_GLYPH)])


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(mb.position, 1.12)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(mb.position, 1.0 / 1.12)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.device != InputEvent.DEVICE_ID_EMULATION:
			# A right click orders at once, as on the land (a touch screen goes through the Go bar); in 3D the right drag
			# turns (across) and tilts (up and down) the table.
			if mb.pressed:
				_rmb_pos = mb.position
				_rmb_moved = false
			elif not _rmb_moved and interactive and _touch.is_empty():
				_right_click(mb.position)
			if v3 != null:
				_rmb = mb.pressed
				if not mb.pressed:
					_turning = false
		return
	if e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		_mark_hover_update(mm.position)
		if (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0 and mm.position.distance_to(_rmb_pos) > DRAG_PX:
			_rmb_moved = true
		if v3 != null and _rmb:
			_v3_drag_turn(-mm.relative.x * deg_to_rad(0.3), mm.relative.y * 0.2, get_viewport_rect().size * 0.5)
		return
	if e is InputEventKey and (e as InputEventKey).pressed:
		var ke := e as InputEventKey
		if hud.controls.visible or (menu != null and menu.visible):
			return
		if ke.ctrl_pressed and ke.keycode == KEY_Z:
			_undo()
			return
		if ke.ctrl_pressed and ke.keycode == KEY_A:
			_select_class("all")
			return
		if ke.keycode >= KEY_1 and ke.keycode <= KEY_9 and not ke.echo and not ke.alt_pressed:
			# Control groups: the digit selects, Ctrl+digit sets, Shift+digit adds; a digit 1 to 3 that is no group's sets the speed.
			var gn := ke.keycode - KEY_0
			if ke.ctrl_pressed:
				_group_assign(gn, "set")
			elif ke.shift_pressed:
				_group_assign(gn, "add")
			elif _groups.has(gn):
				_group_select(gn)
			elif gn <= 3:
				_on_speed([4, 8, 16][gn - 1])
			return
		match ke.keycode:
			KEY_SPACE, KEY_P:
				_pause_pressed()
			KEY_EQUAL, KEY_KP_ADD:
				_step_speed(1)
			KEY_MINUS, KEY_KP_SUBTRACT:
				_step_speed(-1)
			KEY_F1:
				_open_controls()
			KEY_F:
				var lv := selected_live()
				if not lv.is_empty():
					_on_toggle_set("atwill", 0 if sim.s_fire[lv[0]] != 0 else 1)
			KEY_H:
				if not selected_live().is_empty():
					_on_sea_chip("hold")
			KEY_ENTER, KEY_KP_ENTER:
				if deploying():
					deploy_ready()
			KEY_ESCAPE:
				_deselect()
			_:
				if not ke.echo and Controls.action_for_key(ke, "battle") == "orders_overlay":
					hud.orders_button.button_pressed = not hud.orders_button.button_pressed
				elif v3 != null and not ke.echo and Controls.action_for_key(ke, "battle") == "camera_map":
					_map_toggle()
		return
	if e is InputEventScreenTouch:
		var t := e as InputEventScreenTouch
		if t.pressed:
			_touch[t.index] = t.position
			if _touch.size() == 1:
				_press_pos = t.position
				_press_t = _clock
				_dragging = false
				_boxing = false
				_press_shift = _shift_held()
				_lp_fired = false
				_dep_drag = -1
				_dep_dragging = false
				if deploying() and interactive:
					var ds := v3.ship_at(t.position) if v3 != null else _ship_at(_world(t.position))
					if ds >= 0 and sim.u_side[ds] == player_side and _mine(ds):
						_dep_drag = ds
			elif _touch.size() == 2:
				var ps: Array = _touch.values()
				_pinch_d = (ps[0] as Vector2).distance_to(ps[1])
				_boxing = false
				_twist_acc = 0.0
				_twist_on = false
				_twist_prev = 1e9
		else:
			var was := _touch.size()
			_touch.erase(t.index)
			if _touch.is_empty():
				_turning = false
				_twist_on = false
				_twist_acc = 0.0
				_c3 = Vector2(-1e9, -1e9)
			if was == 1:
				if _dep_dragging:
					_dep_drop()
				elif _lp_fired:
					pass   # (the long press on a ship entered add mode: not a tap)
				elif _boxing:
					_box_select()
				elif not _dragging:
					_tap(t.position)
				_boxing = false
				_dragging = false
				_dep_drag = -1
				_dep_dragging = false
	elif e is InputEventScreenDrag:
		var d := e as InputEventScreenDrag
		var prev: Vector2 = _touch.get(d.index, d.position)
		_touch[d.index] = d.position
		if _touch.size() >= 2:
			if v3 != null and _touch.size() >= 3 and selection.is_empty():
				_v3_three()
				_dragging = true
				return
			var ps2: Array = _touch.values()
			var nd := (ps2[0] as Vector2).distance_to(ps2[1])
			var mid := ((ps2[0] as Vector2) + (ps2[1] as Vector2)) * 0.5
			if _pinch_d > 1.0:
				_zoom_at(mid, nd / _pinch_d)
			_pinch_d = nd
			_pan_px((d.position - prev) * 0.5)
			_dragging = true
			return
		if _dep_drag >= 0 and not _dragging and not _boxing and (_dep_dragging or d.position.distance_to(_press_pos) > DRAG_PX):
			# (The deployment: a drag that began on a ship of ours moves her.)
			_dep_dragging = true
			_lp_fired = true
			_dep_to = _world(d.position)
			return
		if not _dragging and not _boxing and d.position.distance_to(_press_pos) > DRAG_PX:
			if _press_shift or _clock - _press_t >= LONG_PRESS:
				_boxing = true
				_box_a = _press_pos if v3 != null else _world(_press_pos)
			else:
				_dragging = true
		if _boxing:
			_box_b = d.position if v3 != null else _world(d.position)
		elif _dragging:
			_pan_px(d.position - prev)


func _ship_at(w: Vector2) -> int:
	var best := -1
	var bd := 1e9
	var pick := 22.0 / camera.zoom.x
	for s in sim.n_units:
		var st := sim.u_state[s]
		if st == SeaSim.S_SUNK or st == SeaSim.S_FLED:
			continue
		var r := maxf(ST.stat(sim.s_type[s], "len") * 0.6 * VIS, pick)
		var d := _pos(s).distance_to(w)
		if d < r and d < bd:
			bd = d
			best = s
	return best


func _tap(screen: Vector2) -> void:
	if not interactive:
		return
	var w := _world(screen)
	var s := v3.ship_at(screen) if v3 != null else _ship_at(w)
	var double := _clock - _last_tap_t < DOUBLE_TAP and s == _last_tap_ship
	_last_tap_t = _clock
	_last_tap_ship = s
	if s >= 0 and sim.u_side[s] == player_side:
		if sim.u_state[s] != SeaSim.S_SAIL:
			return
		if not _mine(s):
			_not_mine_hint(s)
			return
		var addh := _shift_held() or _ctrl_held()
		if addh or (add_mode and not double):
			toggle_ship(s)
			return
		if double:
			selection = _fleet_ships()
		else:
			selection = [s]
		arm = ""
		AudioFx.click()
		_refresh_bar()
		return
	if add_mode:
		set_add_mode(false)   # a tap anywhere but on a ship of ours ends add mode (and gives no order)
		return
	var mine := selected_live()
	if mine.is_empty():
		return
	if deploying():
		if s >= 0:
			_show_hint("The battle has not begun: place your ships, then Start battle.")
			return
		_dep_place(mine, w, dep_form if mine.size() > 1 else "")
		return
	if s >= 0:
		# An enemy: engage her, or board her when Board is armed.
		var typ := SeaSim.O_BOARD if arm == "board" else SeaSim.O_TARGET
		if sim.u_state[s] == SeaSim.S_STRUCK:
			typ = SeaSim.O_BOARD  # a struck ship is taken by laying her alongside
		_undo_begin("Board" if typ == SeaSim.O_BOARD else "Engage")
		_ghost_clear()
		for k in mine:
			order({"tick": sim.tick, "type": typ, "unit": k, "target": s})
		if mine.size() > 1:
			_show_hint("%d ships %s %s." % [mine.size(), "board" if typ == SeaSim.O_BOARD else "engage", _name(s)])
		arm = ""
		_fx.append(["flash", _pos(s), 0.0, 0, 0])
		AudioFx.play("order_ok", 0.6, 0.0, "ui")
		get_tree().create_timer(0.15).timeout.connect(_refresh_bar)
		return
	arm = ""
	# The sea: sail there. On a touch screen a ghost of the ships at their places and the Go bar come first (a right click
	# on a desktop orders at once, as on the land).
	if _confirm_orders() and not _tap_now:
		_ghost_set(w)
		return
	_ghost_clear()
	_sail_to(w, mine)


var _tap_now := false

## A right click: the sea or an enemy orders at once; one of our own ships is not a target.
func _right_click(pos: Vector2) -> void:
	if hud.is_over_ui(pos) or selected_live().is_empty():
		return
	var s := v3.ship_at(pos) if v3 != null else _ship_at(_world(pos))
	if s >= 0 and sim.u_side[s] == player_side:
		return
	_tap_now = true
	_tap(pos)
	_tap_now = false


func _form_index() -> int:
	for i in FORMS.size():
		if FORMS[i][2] == formation:
			return i
	return 0


# ---------------------------------------------------------- multi-select ---

func _shift_held() -> bool:
	return test_shift or Input.is_key_pressed(KEY_SHIFT)


func _ctrl_held() -> bool:
	return test_ctrl or Input.is_key_pressed(KEY_CTRL)


## Every ship of the player's that is under sail and that this player commands.
func _fleet_ships() -> Array[int]:
	var out: Array[int] = []
	for k in sim.n_units:
		if sim.u_side[k] == player_side and sim.u_state[k] == SeaSim.S_SAIL and _mine(k):
			out.append(k)
	return out


static func _same_set(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for x in a:
		if not b.has(x):
			return false
	return true


## The selection's live ships (the ones the orders go to).
func selected_live() -> Array[int]:
	var mine: Array[int] = []
	for k in selection:
		if sim.u_side[k] == player_side and sim.u_state[k] == SeaSim.S_SAIL and _mine(k):
			mine.append(k)
	return mine


## Shift / Ctrl click, a card, add mode: the ship joins the set or leaves it (the first of the set stays the focus).
func toggle_ship(s: int) -> void:
	if selection.has(s):
		selection.erase(s)
	else:
		selection.append(s)
	arm = ""
	AudioFx.click()
	_refresh_bar()


func set_add_mode(on: bool) -> void:
	if add_mode == on:
		return
	add_mode = on
	_update_selection_marks()


## The slots a tap at `w` gives these ships: Line abreast (across the way, 70 m apart, the order they are in), Line ahead (a
## column along the leader's course to the tap, 90 m apart: the leader the one nearest the tap, the rest in order of distance),
## As they are (each keeps its offset from the group's centre). Index-aligned with `mine`; clamped to the field.
func formation_slots(mine: Array[int], w: Vector2, kind: String) -> PackedVector2Array:
	return formation_plan(mine, w, kind)[0]


## formation_slots with each ship's place in the formation: [slots, ranks] (ranks 1-based, index-aligned with `mine`: from the
## left across the line for Line abreast, from the leader for Line ahead, by selection order for As they are).
## (2026-11-26) Line abreast gives the places across the way to the ships in the order they lie across it, then swaps any two
## ships whose courses would cross (a swap of two crossing segments always shortens the sum, so it ends with no crossing pair).
func formation_plan(mine: Array[int], w: Vector2, kind: String) -> Array:
	var out := PackedVector2Array()
	out.resize(mine.size())
	var ranks := PackedInt32Array()
	ranks.resize(mine.size())
	var lo := Vector2(20, 20)
	var hi := Vector2(sim.field_w - 20, sim.field_h - 20)
	var c := Vector2.ZERO
	for k in mine:
		c += _pos(k)
	c /= maxi(mine.size(), 1)
	match kind:
		"ahead":
			var order_idx: Array[int] = []
			for i in mine.size():
				order_idx.append(i)
			order_idx.sort_custom(func(a: int, b: int) -> bool:
				var da := _pos(mine[a]).distance_to(w)
				var db := _pos(mine[b]).distance_to(w)
				return da < db if da != db else mine[a] < mine[b])
			var lead := mine[order_idx[0]]
			var dir := Vector2.from_angle(_head(lead))
			if _pos(lead).distance_to(w) > 1.0:
				dir = (w - _pos(lead)).normalized()
			for r in order_idx.size():
				out[order_idx[r]] = (w - dir * FORM_AHEAD_M * r).clamp(lo, hi)
				ranks[order_idx[r]] = r + 1
		"asis":
			for i in mine.size():
				out[i] = (w + _pos(mine[i]) - c).clamp(lo, hi)
				ranks[i] = i + 1
		_:
			# The places across the way go to the ships in the order they lie across it.
			var dir2 := (w - c).normalized() if w.distance_to(c) > 1.0 else Vector2.RIGHT
			var across := Vector2(-dir2.y, dir2.x)
			var by_across: Array[int] = []
			for i in mine.size():
				by_across.append(i)
			by_across.sort_custom(func(a: int, b: int) -> bool:
				var pa := _pos(mine[a]).dot(across)
				var pb := _pos(mine[b]).dot(across)
				return pa < pb if pa != pb else mine[a] < mine[b])
			var places := PackedVector2Array()
			places.resize(mine.size())
			for r in mine.size():
				places[r] = (w + across * ((r - (mine.size() - 1) * 0.5) * FORM_ABREAST_M)).clamp(lo, hi)
			# slot_of[i]: the place index ship i takes; start from the across order, then uncross.
			var slot_of := PackedInt32Array()
			slot_of.resize(mine.size())
			for r in by_across.size():
				slot_of[by_across[r]] = r
			for _pass in (12 if form_uncross else 0):
				var swapped := false
				for i in mine.size():
					for j in range(i + 1, mine.size()):
						var pi := _pos(mine[i])
						var pj := _pos(mine[j])
						var cur := pi.distance_to(places[slot_of[i]]) + pj.distance_to(places[slot_of[j]])
						var alt := pi.distance_to(places[slot_of[j]]) + pj.distance_to(places[slot_of[i]])
						if alt < cur - 0.01:
							var t := slot_of[i]
							slot_of[i] = slot_of[j]
							slot_of[j] = t
							swapped = true
				if not swapped:
					break
			for i in mine.size():
				out[i] = places[slot_of[i]]
				ranks[i] = slot_of[i] + 1
	return [out, ranks]


func _box_select() -> void:
	var r := Rect2(_box_a, _box_b - _box_a).abs()
	var got: Array[int] = []
	if v3 != null:
		# (3D: the box is a screen rectangle over the ships' projected centres)
		for s in v3.ships_in_rect(r, player_side):
			if _mine(s):
				got.append(s)
	else:
		for s in sim.n_units:
			if sim.u_side[s] == player_side and sim.u_state[s] == SeaSim.S_SAIL and r.has_point(_pos(s)) and _mine(s):
				got.append(s)
	if not got.is_empty():
		if add_mode or _ctrl_held():
			for s in got:
				if not selection.has(s):
					selection.append(s)
		else:
			selection = got
		arm = ""
		_refresh_bar()


# ------------------------------------------------------------- deployment ---

## True while the battle is in its deployment (sim PH_DEPLOY).
func deploying() -> bool:
	return sim != null and sim.phase == SeaSim.PH_DEPLOY


func _dep_form_index() -> int:
	for i in DEP_FORMS.size():
		if DEP_FORMS[i][2] == dep_form:
			return i
	return 0


## Start battle (solo) / Ready (co-op).
func deploy_ready() -> void:
	if not deploying() or not interactive:
		return
	_count("deploy_ready")
	AudioFx.click()
	if coop != null:
		if coop.can_issue():
			coop.issue({"type": SeaSim.O_READY})
		return
	sim.queue_order({"tick": sim.tick, "type": SeaSim.O_READY, "who": 0})
	if speed_q == 0:
		_set_speed(4)  # (a ready player wants the battle to run)


## Ships `ships` placed at w (metres): one keeps her heading; several take formation `kind` ("" keeps their shape).
func _dep_place(ships: Array[int], w: Vector2, kind: String) -> void:
	if ships.is_empty():
		return
	if kind == "":
		var c := Vector2.ZERO
		for k in ships:
			c += _pos(k)
		c /= ships.size()
		for k in ships:
			var p := w + _pos(k) - c
			order({"tick": sim.tick, "type": SeaSim.O_PLACE, "unit": k, "x": int(p.x), "y": int(p.y), "facing": -1})
	else:
		var pl: Array = sim.form_places(ships, kind, player_side, int(w.x), int(w.y))
		for i in ships.size():
			var q: Array = pl[i]
			order({"tick": sim.tick, "type": SeaSim.O_PLACE, "unit": ships[i], "x": int(q[0]), "y": int(q[1]), "facing": int(q[2])})
	AudioFx.play("order_ok", 0.6, 0.0, "ui")


## The formation picked in the bar, applied at once to the selected ships (two or more), else to the whole fleet, about
## their middle (kept inside the zone).
func dep_apply_form() -> void:
	if not deploying():
		return
	var ships := selected_live()
	if ships.size() < 2:
		ships = _fleet_ships()
	if ships.is_empty():
		return
	var c := Vector2.ZERO
	for k in ships:
		c += _pos(k)
	c /= ships.size()
	var z: Vector2i = sim.deploy_clamp(player_side, int(c.x), int(c.y))
	_dep_place(ships, Vector2(z), dep_form)


## The end of a drag that began on a ship of ours: she goes where it ended; when she is one of the selected ships, the
## set moves with her, each keeping its place.
func _dep_drop() -> void:
	var s := _dep_drag
	_dep_drag = -1
	_dep_dragging = false
	if s < 0 or not deploying():
		return
	var ships: Array[int] = [s]
	var live := selected_live()
	if live.has(s) and live.size() > 1:
		ships = live
	var off := _dep_to - _pos(s)
	for k in ships:
		var p := _pos(k) + off
		order({"tick": sim.tick, "type": SeaSim.O_PLACE, "unit": k, "x": int(p.x), "y": int(p.y), "facing": -1})
	if not selection.has(s):
		selection = [s]
		_refresh_bar()
	AudioFx.play("order_ok", 0.6, 0.0, "ui")


## (2D) Each side's deployment zone: ours tinted blue with the brass rule round it, the enemy's faint red; the dragged
## ships' places as rings.
func _draw_zones_2d(zoom: float, lw: float) -> void:
	for side in 2:
		var poly: PackedVector2Array = sim.deploy_poly(side)
		if poly.size() < 3:
			continue
		var mine := side == player_side
		var col := SeaKey.col("zone") if mine else Color(1.0, 0.4, 0.3)
		_ships.draw_colored_polygon(poly, Color(col, 0.16 if mine else 0.06))
		var ring := poly.duplicate()
		ring.append(poly[0])
		if mine:
			BrassRule.band(_ships, ring, 1.0, zoom)
		else:
			_ships.draw_polyline(ring, Color(col, 0.5), lw)
	for g in dep_ghosts():
		_ships.draw_arc(g, 14.0 * lw + 4.0, 0, TAU, 24, Color(1, 0.92, 0.6, 0.9), 2.0 * lw)


## The places a drag in progress would give (metres; empty when none).
func dep_ghosts() -> PackedVector2Array:
	var out := PackedVector2Array()
	if not _dep_dragging or _dep_drag < 0:
		return out
	var ships: Array[int] = [_dep_drag]
	var live := selected_live()
	if live.has(_dep_drag) and live.size() > 1:
		ships = live
	var off := _dep_to - _pos(_dep_drag)
	for k in ships:
		var p := _pos(k) + off
		out.append(Vector2(sim.deploy_clamp(player_side, int(p.x), int(p.y))))
	return out


## (3D) The zones on the HUD from projected points (the sea is flat at 0).
func _draw_zones_3d() -> void:
	for side in 2:
		var poly: PackedVector2Array = sim.deploy_poly(side)
		if poly.size() < 3:
			continue
		var mine := side == player_side
		var col := SeaKey.col("zone") if mine else Color(1.0, 0.4, 0.3)
		var pts := PackedVector2Array()
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var n := maxi(int(a.distance_to(b) / 60.0), 1)
			for k in n:
				pts.append(v3.project(a.lerp(b, float(k) / n), 0.0))
		if Geometry2D.triangulate_polygon(pts).size() > 0:
			_marks.draw_colored_polygon(pts, Color(col, 0.12 if mine else 0.06))
		var ring := pts.duplicate()
		ring.append(pts[0])
		if mine:
			_marks.draw_polyline(ring, Color(BrassRule.BRASS_LO, 0.8), 5.0)
			_marks.draw_polyline(ring, Color(BrassRule.BRASS, 0.95), 3.0)
		else:
			_marks.draw_polyline(ring, Color(col, 0.55), 1.5)
	for g in dep_ghosts():
		_marks.draw_arc(v3.project(g, 0.0), 16.0, 0, TAU, 24, Color(1, 0.92, 0.6, 0.9), 2.0)


# ------------------------------------------------------------------ co-op ---

func _mine(s: int) -> bool:
	return coop == null or coop.can_order(s)


func _not_mine_hint(s: int) -> void:
	if coop == null or coop_hud == null:
		return
	var c: int = coop.ls.commander(s) if coop.ls != null else -1
	coop_hud.flash("%s commands this ship." % (coop.player_name(c) if c >= 0 else "Nobody"), 2.0)


func _coop_ready() -> void:
	coop.auto_update = false
	coop_hud = CoopHud.new()
	coop_hud.region_name = coop_region
	add_child(coop_hud)
	coop_hud.build(coop, hud)
	coop_hud.leave_pressed.connect(func(): exit_requested.emit())
	coop.changed.connect(_prune_selection)
	coop.resolved.connect(func():
		coop_hud.flash("The result is in on the server. Back to the campaign when you like.", 8.0))
	coop.note.connect(func(text: String, _kind: String): coop_hud.flash(text, 4.0))


## Four times a second: Continue at the end opens once the final frame is there.
func _coop_hud_tick() -> void:
	var ls = coop.ls
	if _cont_btn != null and _cont_btn.disabled and (ls == null or coop.final_frame >= 0):
		_cont_btn.disabled = false
		_cont_btn.text = "Continue"


## The session runs the lockstep frames due (wall time) and the sim steps
## with them; the view follows its sim (a snapshot restore swaps it).
func _coop_step(delta: float) -> void:
	if coop.ls != null and coop.ls.sim != sim:
		_rebind(coop.ls.sim)
	var n := sim.n_units
	var bx := PackedFloat32Array()
	var by := PackedFloat32Array()
	var bh := PackedFloat32Array()
	bx.resize(n)
	by.resize(n)
	bh.resize(n)
	for s in n:
		bx[s] = sim.s_x[s] / 1024.0
		by[s] = sim.s_y[s] / 1024.0
		bh[s] = sim.heading(s) * TAU / 1024.0
	var steps: int = coop.update(delta)
	_coop_test_aids()
	var ls = coop.ls
	if ls == null:
		_calpha = 1.0
		speed_q = 0
		return
	if ls.sim != sim:
		_rebind(ls.sim)
	elif steps > 0:
		_px = bx
		_py = by
		_ph = bh
	speed_q = 0 if ls.paused != 0 else int(ls.speed_q)
	var a := 1.0
	if ls.paused == 0:
		var fr: float = clampf(coop.wall_acc / TICK_SEC, 0.0, 1.0)
		a = fr if ls.speed_q >= 4 else clampf((ls.acc + fr * ls.speed_q) / 4.0, 0.0, 1.0)
	_calpha = a


## The session started or restored a snapshot: follow its sim.
func _rebind(s) -> void:
	sim = s
	hud.sea = s
	marks.reset(s)
	_snap_prev()
	if v3 != null:
		v3.rebind()
	_ev_seen = sim.ev_n  # (a restored sim's past events are not replayed)
	_decided_at = -1.0 if sim.decided_tick < 0 else _clock
	_prune_selection()
	if selection.is_empty():
		for k in sim.n_units:
			if sim.u_side[k] == player_side and sim.u_state[k] == SeaSim.S_SAIL and _mine(k):
				selection.append(k)
				break
	_refresh_bar()


func _prune_selection() -> void:
	var keep: Array[int] = []
	for s in selection:
		if _mine(s) and sim.u_state[s] == SeaSim.S_SAIL:
			keep.append(s)
	if keep != selection:
		selection = keep
		_refresh_bar()


## The team-mates the selection can be given to: the other players taking
## part on this side, ascending.
func _gift_targets() -> Array:
	if coop == null or coop.ls == null:
		return []
	var out: Array = []
	for p in coop.teammates_in(coop.me):
		if coop.ls.side_of(int(p)) == player_side:
			out.append(int(p))
	return out


func _gift() -> void:
	var tos := _gift_targets()
	if tos.is_empty() or selection.is_empty():
		return
	if tos.size() == 1:
		_gift_to(int(tos[0]))
	elif coop_hud != null:
		coop_hud.pick_gift(tos, _gift_to)


func _gift_to(to: int) -> void:
	if selection.is_empty() or coop == null or coop.ls == null or not coop.ls.is_active(to):
		return
	coop.gift(selection, to)
	coop_hud.flash("%d ship%s given to %s." % [selection.size(), "" if selection.size() == 1 else "s", coop.player_name(to)], 2.5)
	selection.clear()
	_refresh_bar()


## Another player takes part and is connected (leaving hands them our ships).
func _coop_others_in() -> bool:
	if coop == null or coop.ls == null:
		return false
	for p in coop.ls.active_players():
		if p != coop.me and coop.connected(p):
			return true
	return false


## Who takes our ships when we leave: a connected player of our side, else
## the battle AI.
func _coop_heir_name() -> String:
	var side: int = coop.ls.side_of(coop.me)
	for p in coop.ls.side_players(side):
		if p != coop.me and coop.connected(p):
			return coop.player_name(p)
	return "the battle AI"


## Leaving a live sea battle: what to upload from this device ({res,
## decided}; {}: nothing - another player carries on or the host uploads).
## Leaves the room either way.
func coop_exit_result() -> Dictionary:
	if coop.ls == null:
		coop.leave()
		return {}
	var res: Dictionary = coop.final_result if not coop.final_result.is_empty() else sim.result()
	var out := {}
	if sim.winner >= 0:
		if coop.should_upload():
			coop.announce_upload()
			out = {"res": res, "decided": true}
	elif not _coop_others_in():
		# The last one here: a forfeit, as in a solo battle.
		out = {"res": res, "decided": false}
	coop.leave()
	return out


## Testing aids (as the land view's): --coop-start-alone (the host starts
## without waiting), --coop-select=mine (select own ships once it runs),
## --coop-auto-exit (back to the campaign once the battle is over).
func _coop_test_aids() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--coop-start-alone" and coop.phase == "lobby" and coop.is_host() and coop.room.is_open():
			coop.start_battle()
		elif a == "--coop-auto-exit" and coop.final_frame >= 0 and not has_meta("test_exit") and coop.ls != null \
				and coop.ls.frame >= coop.final_frame + 10:
			set_meta("test_exit", true)
			exit_requested.emit()


# ------------------------------------------------------------- deck inset ---
# (N3b) The deck melee of a grappled pair, drawn from the sim's figures
# (sim/sea_sim.gd "deck melee"): the boarder's deck on top, the rail, the
# defender's below, bows to the right.

## Which melee to show: one with a ship of the player's side (the latest),
## else the latest; the outcome stays 2.5 s after it ends.
func _inset_tick(delta: float) -> void:
	var best := -1
	var bt := -1
	for m in sim.n_units:
		if sim.k_on[m] == 0:
			continue
		var t := sim.s_grap[m]
		var ours := sim.u_side[m] == player_side or (t >= 0 and sim.u_side[t] == player_side)
		var key := sim.k_t0[m] + (1 << 20 if ours else 0)
		if key > bt:
			bt = key
			best = m
	if best != _inset_m and best >= 0:
		_inset_m = best
		_inset_t = sim.s_grap[best]
		_inset_end = ""
		_dk_pos.clear()
		_dk_smoke.clear()
	var showing := best >= 0 or (_inset_m >= 0 and _clock - _inset_end_t < 2.5 and _inset_end != "")
	if not showing:
		_inset_m = -1
	_inset.visible = showing and _inset_m >= 0
	if not _inset.visible:
		return
	var vp := get_viewport_rect().size
	var w := clampf(vp.x * 0.42, 220.0, 380.0)
	var h := w * 0.66
	_inset.size = Vector2(w, h)
	_inset.position = Vector2(vp.x - w - 6.0, hud.top_height() + 8.0)
	# Figures ease toward their cells; smoke drifts and fades.
	var base := _inset_m * SeaSim.FIG
	var k := clampf(delta * 9.0 * maxf(speed_q / 4.0, 0.25), 0.0, 1.0)
	for i in SeaSim.FIG:
		var fi := base + i
		if sim.f_n[fi] <= 0:
			_dk_pos.erase(i)
			continue
		var want := Vector2(sim.f_x[fi], sim.f_y[fi])
		_dk_pos[i] = want if not _dk_pos.has(i) else (_dk_pos[i] as Vector2).lerp(want, k)
	var keep: Array = []
	var dt := delta * maxf(speed_q / 4.0, 0.0)
	for sm in _dk_smoke:
		sm[1] = float(sm[1]) + dt
		if float(sm[1]) < 2.2:
			keep.append(sm)
	_dk_smoke = keep
	if sim.k_on[_inset_m] != 0 and speed_q > 0:
		_clash_t -= delta
		if _clash_t <= 0.0:
			_clash_t = 0.45
			AudioFx.play("melee", 0.55, 0.0, "melee")
	_inset.queue_redraw()


func _inset_input(e: InputEvent) -> void:
	var tapped := e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
		and not (e as InputEventMouseButton).pressed
	if tapped and _inset_m >= 0 and _inset_m < sim.n_units:
		_center_on_ship(_inset_m)


func _draw_inset() -> void:
	var m := _inset_m
	if m < 0:
		return
	var c := _inset
	var sz := c.size
	var t := _inset_t
	# The board: a dark wooden frame, the sea in it.
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.16, 0.11, 0.07, 0.94))
	c.draw_rect(Rect2(Vector2(3, 3), sz - Vector2(6, 6)), Color(0.12, 0.3, 0.4))
	var title := "Boarding"
	if t >= 0:
		title = "%s boards %s" % [_short(m), _short(t)]
	c.draw_string(ThemeDB.fallback_font, Vector2(8, 16), title, HORIZONTAL_ALIGNMENT_LEFT, sz.x - 16.0, 12, Color(1, 0.9, 0.6))
	var gw := sim.k_w[m]
	var hb := sim.k_hb[m]
	var gh := hb + sim.k_ht[m]
	if gw <= 0 or gh <= 0:
		return
	var top := 22.0
	var bottom := 30.0
	var cell := minf((sz.x - 16.0) / gw, (sz.y - top - bottom) / (gh + 0.6))
	var org := Vector2((sz.x - cell * gw) * 0.5, top + 2.0)
	var gap := cell * 0.6  # the water between the hulls
	var to_px := func(p: Vector2) -> Vector2:
		var y := p.y * cell + (gap if p.y >= hb else 0.0)
		return org + Vector2(p.x * cell + cell * 0.5, y + cell * 0.5)
	var cols := [_ship_col(m), _ship_col(t) if t >= 0 else _ship_col(m)]
	# The two hulls: planking, rail, masts.
	for side in 2:
		var x0 := sim.k_ax0[m] if side == 0 else sim.k_bx0[m]
		var ln := sim.k_la[m] if side == 0 else sim.k_lb[m]
		var y0 := 0 if side == 0 else hb
		var rows := hb if side == 0 else gh - hb
		var r := Rect2(org + Vector2(x0 * cell, y0 * cell + (gap if side == 1 else 0.0)), Vector2(ln * cell, rows * cell))
		var bow := r.position.x + r.size.x
		var hull := PackedVector2Array([r.position + Vector2(-cell * 0.2, -cell * 0.15), Vector2(bow - cell * 0.6, r.position.y - cell * 0.15),
			Vector2(bow + cell * 0.9, r.get_center().y), Vector2(bow - cell * 0.6, r.end.y + cell * 0.15),
			Vector2(r.position.x - cell * 0.2, r.end.y + cell * 0.15)])
		c.draw_colored_polygon(hull, COL_HULL)
		var dk := PackedVector2Array()
		var ctr := r.get_center()
		for v in hull:
			dk.append(ctr + (v - ctr) * Vector2(0.94, 0.8))
		c.draw_colored_polygon(dk, COL_DECK)
		# Planks along her length, the seams darker; a grating amidships.
		var nplank := int(rows * 2)
		for k2 in range(1, nplank):
			var py := r.position.y + r.size.y * k2 / nplank
			c.draw_line(Vector2(r.position.x, py), Vector2(bow - cell * 0.4, py), Color(0.45, 0.33, 0.2, 0.55), 1.0)
		c.draw_rect(Rect2(ctr - Vector2(cell * 0.7, cell * 0.35), Vector2(cell * 1.4, cell * 0.7)), Color(0.32, 0.22, 0.13, 0.8))
		var rail := hull.duplicate()
		rail.append(hull[0])
		c.draw_polyline(rail, (cols[side] as Color).darkened(0.25), maxf(cell * 0.14, 1.5), true)
		var ty := sim.s_type[m] if side == 0 else (sim.s_type[t] if t >= 0 else 0)
		for f in SeaSim._masts(ty):
			var mx := x0 + ln / 2 + int(f) * ln / 100
			var mp: Vector2 = to_px.call(Vector2(mx, y0 + rows / 2))
			c.draw_circle(mp + Vector2(1.5, 1.5), cell * 0.36, Color(0, 0, 0, 0.3))
			c.draw_circle(mp, cell * 0.33, Color(0.35, 0.24, 0.14))
	# Grapnel lines across the gap.
	var gy0 := org.y + hb * cell
	for k3 in 5:
		var gx := org.x + (gw * cell) * (0.15 + 0.17 * k3)
		c.draw_line(Vector2(gx, gy0 - cell * 0.2), Vector2(gx + cell * 0.3, gy0 + gap + cell * 0.2), Color(0.1, 0.07, 0.04), 1.2)
	# The men: shadows first, then each group as a little crowd.
	var base := m * SeaSim.FIG
	for i in _dk_pos:
		var p: Vector2 = to_px.call(_dk_pos[i])
		c.draw_circle(p + Vector2(cell * 0.12, cell * 0.16), cell * 0.4, Color(0, 0, 0, 0.25))
	for i in _dk_pos:
		var fi := base + int(i)
		var n := sim.f_n[fi]
		if n <= 0:
			continue
		var p2: Vector2 = to_px.call(_dk_pos[i])
		var col: Color = cols[sim.f_side[fi]]
		var kind := sim.f_kind[fi]
		var men := clampi(n, 1, 5)
		var r2 := cell * 0.17
		for j in men:
			var off := Vector2(cos(j * 2.4 + i), sin(j * 2.4 + i)) * (cell * 0.22 if men > 1 else 0.0)
			var body := col.darkened(0.15) if kind != 1 else col.darkened(0.35)
			c.draw_circle(p2 + off, r2, body)
			c.draw_circle(p2 + off + Vector2(0, -r2 * 0.4), r2 * 0.55, Color(0.86, 0.7, 0.55) if kind != 2 else Color(0.12, 0.1, 0.08))
		if kind == 2:
			c.draw_arc(p2, cell * 0.42, 0, TAU, 16, Color(1, 0.85, 0.3), 1.6, true)
		elif kind == 1:
			c.draw_line(p2 + Vector2(-r2, -r2), p2 + Vector2(r2, r2), Color(0.95, 0.95, 0.9, 0.8), 1.0)
		# Cold steel: sparks where it struck this moment.
		if sim.tick - sim.f_hit[fi] <= 1 and (int(i) + int(_clock * 8.0)) % 3 == 0:
			var fl := absf(sin(_clock * 23.0 + i))
			var sp := p2 + Vector2(cell * 0.2 * sin(i * 1.7), cell * 0.5 if sim.f_side[fi] == 0 else -cell * 0.5)
			for q in 4:
				var a := q * PI / 2.0 + PI / 4.0 + _clock * 9.0
				c.draw_line(sp, sp + Vector2(cos(a), sin(a)) * cell * (0.1 + 0.12 * fl), Color(1, 0.95, 0.7, 0.85), 1.0)
	# Powder smoke (pistols, muskets) drifting off.
	for sm in _dk_smoke:
		var age := float(sm[1])
		var sp2: Vector2 = to_px.call(sm[0]) + Vector2(age * cell * 0.7, -age * cell * 0.25)
		c.draw_circle(sp2, cell * (0.22 + age * 0.3) * float(sm[2]), Color(0.9, 0.9, 0.86, 0.38 * (1.0 - age / 2.2)))
	# Each side's men and heart.
	var men_n := [0, 0]
	for i2 in SeaSim.FIG:
		if sim.f_n[base + i2] > 0:
			men_n[sim.f_side[base + i2]] += sim.f_n[base + i2]
	var by := sz.y - bottom + 4.0
	for side in 2:
		var x := 8.0 + side * (sz.x * 0.5)
		var bw := sz.x * 0.5 - 16.0
		var mor := clampf(sim.k2_mor[m * 2 + side] / 100.0, 0.0, 1.0)
		c.draw_rect(Rect2(x, by, bw, 6), Color(0, 0, 0, 0.6))
		var bc: Color = cols[side]
		if bc.get_luminance() < 0.35:
			bc = bc.lightened(0.5)
		c.draw_rect(Rect2(x, by, bw * mor, 6), bc)
		var lbl := "%s %d men%s" % ["Boarders" if side == 0 else "Defenders", int(men_n[side]),
			"" if sim.k2_cap[m * 2 + side] != 0 else ", captain down"]
		c.draw_string(ThemeDB.fallback_font, Vector2(x, by + 19), lbl, HORIZONTAL_ALIGNMENT_LEFT, bw, 11, Color(0.95, 0.92, 0.85))
	if _inset_end != "" and sim.k_on[m] == 0:
		c.draw_rect(Rect2(Vector2(6, sz.y * 0.38), Vector2(sz.x - 12, 26)), Color(0, 0, 0, 0.7))
		c.draw_string(ThemeDB.fallback_font, Vector2(12, sz.y * 0.38 + 18), _inset_end, HORIZONTAL_ALIGNMENT_CENTER, sz.x - 24, 13,
			Color(1, 0.9, 0.6))


## A ship's short name for the inset title.
func _short(s: int) -> String:
	var d: Dictionary = (scenario.get("units", []) as Array)[s]
	if d.has("nm"):
		return str(d["nm"])
	return ("our " if sim.u_side[s] == player_side else "the enemy ") + ST.name_of(sim.s_type[s]).to_lower()
