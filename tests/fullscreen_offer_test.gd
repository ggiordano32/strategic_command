extends SceneTree
## The full-screen offer (game/fullscreen_offer.gd): the pure rule and the chip's behaviour.
##   godot --headless --script res://tests/fullscreen_offer_test.gd
const FO := preload("res://game/fullscreen_offer.gd")
var fails := 0

func _check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", what)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	# the pure rule
	_check(FO.should_offer(true, false, 1.0e9, true), "lost while hidden -> offer")
	_check(FO.should_offer(true, false, 900.0, false), "lost within 1.5 s of a visibility change -> offer")
	_check(FO.should_offer(true, false, -900.0, false), "lost just before a visibility change -> offer")
	_check(not FO.should_offer(true, false, 20000.0, false), "lost visible, long after any change -> no offer")
	_check(not FO.should_offer(false, false, 100.0, true), "never fullscreen -> no offer")
	_check(not FO.should_offer(true, true, 100.0, true), "still fullscreen -> no offer")
	# the chip
	var o = FO.new()
	var taps := [0]
	o.request = func(): taps[0] += 1
	root.add_child(o)
	await process_frame
	o.update(false, false, 1.0e9)
	_check(not o.is_shown(), "never fullscreen: hidden")
	o.update(true, false, 1.0e9)
	_check(not o.is_shown() and o.was_full, "fullscreen seen")
	o.update(false, true, 1.0e9)           # lost while hidden
	_check(not o.is_shown(), "page hidden: not shown yet")
	o.update(false, false, 1.0e9, true)    # visible again
	_check(o.is_shown(), "visible again after a loss while hidden: shown")
	o.update(false, false, 1.0e9)
	_check(o.is_shown(), "stays shown without a time-out")
	o.update(true, false, 1.0e9)
	_check(not o.is_shown(), "fullscreen back on by another route: hidden")
	# on purpose: lost while visible, long after a change
	o.update(false, false, 30000.0)
	_check(not o.is_shown(), "left on purpose: no chip")
	# dismissed stays away until the next loss
	o.update(true, false, 1.0e9)
	o.update(false, false, 500.0)
	_check(o.is_shown(), "within 1.5 s of a change: shown")
	var x: Button = o._chip.find_child("fullscreen_x", true, false)
	x.pressed.emit()
	_check(not o.is_shown(), "x dismisses")
	o.update(false, false, 500.0)
	_check(not o.is_shown(), "dismissed: stays away")
	o.update(true, false, 1.0e9)
	o.update(false, true, 1.0e9)
	o.update(false, false, 1.0e9, true)
	_check(o.is_shown(), "next loss: shown again")
	# the press path
	var go: Button = o._chip.find_child("fullscreen_go", true, false)
	_check(go != null and go.action_mode == BaseButton.ACTION_MODE_BUTTON_RELEASE, "button acts on release (a touch is a browser's user gesture at its end)")
	go.pressed.emit()
	_check(taps[0] == 1 and o.is_shown(), "the tap requests fullscreen once; the chip stays until it is on")
	o.update(false, false, 1.0e9)
	_check(o.is_shown(), "request refused: still offered")
	o.update(true, false, 1.0e9)
	_check(not o.is_shown(), "fullscreen on: the chip goes")
	print("RESULT: ", "PASS" if fails == 0 else "FAIL")
	quit(1 if fails else 0)
