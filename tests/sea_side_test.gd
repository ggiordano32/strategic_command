extends SceneTree
## The side edge check (2026-11-26; docs/design/sea.md "The side edge of the reflected start"): the sea sim has no
## hand. (1) Open-sea galley battles from an exact mirror-image start (tests/sea_mirror_probe.gd) stay mirror images
## until a draw of the battle's RNG changes a hull, a crew or a rig (a missile volley), never by a heading, a place,
## a give-way or a choice: a rule that favours starboard over port (or rounds toward north or west) breaks that first.
## (2) Mirrored galley fights (both sides the AI, the same fleet) on the ns, we and camp starts: side 0 wins a fair
## share of a fixed seed set (deterministic; measured over 72 seeds a cell in the message).
##   godot --headless --script res://tests/sea_side_test.gd
## PASS / FAIL (exit code 1 on a failure).

const MP := preload("res://tests/sea_mirror_probe.gd")
const SSP := preload("res://tests/sea_side_probe.gd")
const SP := preload("res://tests/sea_probe.gd")

const MIRROR := [["trireme:4", [0, 1]], ["quinquereme:1,trireme:2,lembos:1", [0]], ["piragua:3,war_canoe:3", [0]]]
const FAIR_SEEDS := 12   # a cell's seeds 0 .. 11
const FAIR := [["trireme:4", "ns"], ["trireme:4", "we"], ["trireme:4", "camp"], ["trireme:2", "ns"], ["trireme:8", "we"],
	["quinquereme:1,trireme:2,lembos:1", "ns"], ["piragua:3,war_canoe:3", "camp"]]


func _initialize() -> void:
	var bad: Array[String] = []
	for c: Array in MIRROR:
		SP.ships0 = SP._ship_list(str(c[0]))
		SP.ships1 = SP.ships0.duplicate()
		for sd: int in c[1]:
			var r := MP.check(sd, 0)
			if int(r["tick"]) >= 0 and (str(r["why"]) != "hull/crew/rig" or int(r["rng_t"]) < 0 \
					or int(r["tick"]) < int(r["rng_t"])):
				bad.append("mirror %s: %s" % [c[0], r["text"]])
	var w0 := 0
	var n := 0
	for c: Array in FAIR:
		SP.ships0 = SP._ship_list(str(c[0]))
		SP.ships1 = SP.ships0.duplicate()
		var cw := 0
		for sd in FAIR_SEEDS:
			var r := SSP.battle(sd, str(c[1]))
			cw += 1 if int(r["winner"]) == 0 else 0
		w0 += cw
		n += FAIR_SEEDS
		print("  %s %s: side 0 wins %d of %d" % [c[0], c[1], cw, FAIR_SEEDS])
	SP.ships0 = []
	SP.ships1 = []
	# (72 seeds a cell, 2026-11-26: every mirrored galley cell 26-46 of 72 for side 0, was 14-52; pooled ns / we / camp
	# 617 of 1368, 45 %, the camp's coasts and the we start's wind included.)
	if w0 * 100 < n * 30 or w0 * 100 > n * 70:
		bad.append("mirrored galley fights: side 0 won %d of %d (30-70 %% wanted)" % [w0, n])
	if bad.is_empty():
		print("PASS sea side edge: mirror-image galley battles stay mirror images until the RNG; mirrored galley fights side 0 %d of %d (72 seeds a cell: every cell 26-46 of 72, was 14-52)" % [w0, n])
		quit(0)
	else:
		for b in bad:
			print("  ", b)
		print("FAIL sea side edge")
		quit(1)
