extends SceneTree
## The index-order check (2026-11-26; docs/design/sea.md "The index-order edge (as built, 2026-11-26)"): mirrored sea
## battles played twice from the same seed, as listed and with side 1's ships listed first, must play alike tick by
## tick, every ship as her own self in the other run (tests/sea_swap_probe.gd's compare: places, headings, speeds,
## hull, crew, rigging, morale, state, orders, targets, grapples, reloads, fires) to the end, the same winner. The
## battles: the sea_probe fleets on each layout under the AI and with side 0 hove to, galleys (rams, the corvus),
## dugouts with a fire canoe (joint boarding, fire) and fire ships beside a line.
##   godot --headless --script res://tests/sea_swap_test.gd
## PASS / FAIL (exit code 1 on a failure).

const SW := preload("res://tests/sea_swap_probe.gd")
const SP := preload("res://tests/sea_probe.gd")

const CASES := [
	["ai", "ns", "", [1, 2, 3, 4]],
	["ai", "we", "", [5, 6]],
	["ai", "gauge0", "", [7, 8]],
	["ai", "gauge1", "", [9]],
	["ai", "camp", "", [10, 11, 12]],
	["hold", "ns", "", [3, 4]],
	["hold", "camp", "", [6]],
	["ai", "ns", "trireme:2,quinquereme:1,lembos:1", [1, 2]],
	["ai", "camp", "piragua:3,war_canoe:2,fire_canoe:1", [3]],
	["ai", "ns", "frigate:2,sloop:2,fire_ship:1", [4]],
]


func _initialize() -> void:
	var bad: Array[String] = []
	var n := 0
	for c: Array in CASES:
		var ships := str(c[2])
		SP.ships0 = SP._ship_list(ships) if ships != "" else []
		SP.ships1 = SP.ships0.duplicate()
		for sd: int in c[3]:
			var r := SW.compare(sd, str(c[1]), str(c[0]), 9200)
			n += 1
			if int(r["tick"]) >= 0 or int(r["w0"]) != int(r["w1"]) or int(r["w0"]) < 0:
				bad.append("%s %s %s seed %d: %s, winners %d / %d" % [c[0], c[1], ships if ships != "" else "fleets", sd,
					"differs at tick %d (%s)" % [int(r["tick"]), str(r["what"])] if int(r["tick"]) >= 0 else "alike",
					int(r["w0"]), int(r["w1"])])
	SP.ships0 = []
	SP.ships1 = []
	if bad.is_empty():
		print("PASS sea index order: %d mirrored battles play alike tick by tick with side 1's ships listed first (fleets, galleys, dugouts, fire ships; AI and hove to)" % n)
		quit(0)
	else:
		for b in bad:
			print("  ", b)
		print("FAIL sea index order: %d of %d battles differ with the ships listed the other way" % [bad.size(), n])
		quit(1)
