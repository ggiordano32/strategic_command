extends CanvasLayer
## Full-screen offer (autoload "FullscreenOffer"). View layer only: it reads the window mode and, on the web export, the
## page's visibility, and never touches the sim or the campaign state.
##
## The case: the player has Fullscreen on, switches to another app on a phone, and the browser drops fullscreen. Back in
## the game nothing on a touch screen brought it back (the options are not on the battle's bar, F11 is a key). So when
## fullscreen is lost while the page is hidden, or within LOSS_WINDOW_MS of a visibility change, a "Full screen" chip
## shows once the page is visible again, top centre under the bars. A tap asks for fullscreen on the release (a
## browser wants the request after the user's gesture, which for a touch is its end) and the chip goes once it is on. It stays until tapped, dismissed with its x, or
## fullscreen is on again; leaving fullscreen on purpose while the page is visible (Esc, back gesture, the toggle) shows
## nothing. Where fullscreen was never on (iPhone Safari) it never shows.

const Kit := preload("res://game/campaign/ui_kit.gd")

const LOSS_WINDOW_MS := 1500
const POLL_SEC := 0.1
const TOP_Y := 116.0   # logical px: under the battle's top bar and its deployment bar

## The pure rule: offer the chip after this loss?
static func should_offer(was_full: bool, now_full: bool, ms_since_visibility: float, hidden_now: bool) -> bool:
	if not was_full or now_full:
		return false
	return hidden_now or absf(ms_since_visibility) <= float(LOSS_WINDOW_MS)

const JS_HOOK := """
(function () {
	if (window.__scFs) return;
	var F = window.__scFs = { hidden: document.visibilityState === 'hidden', vis: -1e9, loss: -1e9, lossHidden: false };
	document.addEventListener('visibilitychange', function () {
		F.hidden = document.visibilityState === 'hidden';
		F.vis = performance.now();
	});
	function fs() { return !!(document.fullscreenElement || document.webkitFullscreenElement); }
	var was = fs();
	function chg() { var n = fs(); if (was && !n) { F.loss = performance.now(); F.lossHidden = F.hidden; } was = n; }
	document.addEventListener('fullscreenchange', chg);
	document.addEventListener('webkitfullscreenchange', chg);
})();
"""

## What the chip does on a press (a test swaps it so the real window is left alone).
var request: Callable = func(): DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

var was_full := false    # fullscreen seen while the page was visible
var offered := false     # a loss earned the chip and it is not yet tapped, dismissed or obsolete
var _js: JavaScriptObject = null
var _acc := 0.0
var _chip: PanelContainer = null
var _button: Button = null


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.has_feature("web"):
		JavaScriptBridge.eval(JS_HOOK, true)
		_js = JavaScriptBridge.get_interface("__scFs")
	_build()
	_chip.visible = false


func _process(delta: float) -> void:
	_acc += delta
	if _acc < POLL_SEC:
		return
	_acc = 0.0
	var hidden := false
	var lost_hidden := false
	var ms := 1.0e9
	if _js != null:
		hidden = bool(_js.hidden)
		lost_hidden = bool(_js.lossHidden)
		var loss := float(_js.loss)
		var vis := float(_js.vis)
		if loss > -1.0e8 and vis > -1.0e8:
			ms = absf(loss - vis)
	update(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN, hidden, ms, lost_hidden)


## One sample: the window's fullscreen, whether the page is hidden, and the gap in ms between the last loss and the last
## visibility change (lost_hidden: the page was hidden when it was lost). Drives the chip.
func update(now_full: bool, hidden: bool, ms_since_visibility: float, lost_hidden: bool = false) -> void:
	if now_full:
		if not hidden:
			was_full = true
		offered = false
	elif was_full:
		was_full = false
		if should_offer(true, false, ms_since_visibility, hidden or lost_hidden):
			offered = true
	var show := offered and not hidden
	if show and not _chip.visible:
		_tele("shown")
	_chip.visible = show


## The chip stays after the tap until fullscreen is really on (update() clears it): a browser may refuse the request,
## and then the player can tap again.
func _tap() -> void:
	request.call()
	_tele("tapped")


func _dismiss() -> void:
	offered = false
	_chip.visible = false
	_tele("dismissed")


func _tele(action: String) -> void:
	var t = get_node_or_null("/root/Telemetry")   # by path: the autoload is not a compile-time name in tool scripts
	if t != null:
		t.event("fullscreen_offer", {"action": action})


func is_shown() -> bool:
	return _chip != null and _chip.visible


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_chip = PanelContainer.new()
	_chip.name = "fullscreen_chip"
	_chip.add_theme_stylebox_override("panel", Kit.trim_box(Kit.PANEL_BG, 6.0))
	_chip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_chip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_chip.position.y = TOP_Y
	_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_chip)
	var h := Kit.hbox(6)
	_chip.add_child(h)
	_button = Kit.button("Full screen", Callable(), 150, 17)
	_button.name = "fullscreen_go"
	_button.custom_minimum_size.y = 46
	# (on release, the Button default: a browser counts a touch as the user's gesture at touchend / pointerup, not at
	# touchstart, so a request made on the press of the first tap after coming back would be refused)
	_button.icon = glyph()
	Kit.tint_icon(_button, Kit.COL_TEXT)
	_button.add_theme_constant_override("h_separation", 8)
	_button.pressed.connect(_tap)
	h.add_child(_button)
	var x := Kit.button("x", Callable(), 40, 17)
	x.name = "fullscreen_x"
	x.custom_minimum_size.y = 46
	x.tooltip_text = "Dismiss"
	x.pressed.connect(_dismiss)
	h.add_child(x)


## Four corner brackets, 20 x 20, white (the button tints its icon like its text): the "fill the screen" mark.
static func glyph() -> ImageTexture:
	var img := Image.create(20, 20, false, Image.FORMAT_RGBA8)
	for i in range(2, 8):
		for t in 2:
			for p in [Vector2i(i, 2 + t), Vector2i(2 + t, i), Vector2i(19 - i, 2 + t), Vector2i(17 + t, i),
					Vector2i(i, 17 + t), Vector2i(2 + t, 19 - i), Vector2i(19 - i, 17 + t), Vector2i(17 + t, 19 - i)]:
				img.set_pixelv(p, Color.WHITE)
	return ImageTexture.create_from_image(img)
