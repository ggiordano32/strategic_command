extends SceneTree
## A co-op joiner is marked admitted only by an input the lockstep queued (game/net/coop_session.gd _apply_item).
##   godot --headless --script res://tests/coop_admit_test.gd
## No network: a CoopSession with a bare Lockstep is fed "in" stream items. Cases: a good message with a C_ADMIT for me
## sets admitted_at to its frame; the same with "k" a string, an admit at or below the sender's mark, and a duplicate
## message number leave it at -1; an admit for somebody else does not count.
const CoopSession := preload("res://game/net/coop_session.gd")
const Lockstep := preload("res://sim/lockstep.gd")
var fails := 0


func _eq(what: String, got, want) -> void:
	if got != want:
		fails += 1
		print("FAIL %s: got %s want %s" % [what, str(got), str(want)])


func _sess() -> Object:
	var s = CoopSession.new()
	s.me = 2
	s.ls = Lockstep.new()
	s.phase = "live"
	return s


func _msg(s: int, n: int, k, f: int, who: int) -> Dictionary:
	return {"t": "in", "s": s, "p": 0, "n": n, "k": k, "o": [{"type": Lockstep.C_ADMIT, "who": who, "f": f, "keep": 0}]}


func _initialize() -> void:
	var s = _sess()
	s._apply_item(_msg(1, 1, 20, 15, 2))
	_eq("good admit", s.admitted_at, 15)
	s.free()
	s = _sess()
	s._apply_item(_msg(1, 1, "20", 15, 2))
	_eq("k a string", s.admitted_at, -1)
	s.free()
	s = _sess()
	s._apply_item(_msg(1, 1, 10, 5, 3))   # (an admit of somebody else, queued)
	s._apply_item(_msg(2, 2, 20, 8, 2))   # f 8 <= mark 10: late
	_eq("late (at or below the mark)", s.admitted_at, -1)
	s._apply_item(_msg(3, 3, 30, 10, 2))  # f 10 == mark 10: late
	_eq("late (equal to the mark)", s.admitted_at, -1)
	s.free()
	s = _sess()
	s._apply_item(_msg(1, 1, 10, 5, 3))
	_eq("admit for another", s.admitted_at, -1)
	s._apply_item(_msg(2, 1, 40, 30, 2))  # n 1 again: dup
	_eq("duplicate n", s.admitted_at, -1)
	s._apply_item(_msg(3, 2, 40, 30, 2))
	_eq("next good one", s.admitted_at, 30)
	s.free()
	print("coop_admit_test: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails else 0)
