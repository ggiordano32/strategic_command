extends SceneTree
## A town ring squeezed onto a spit is not drawn (TownPlan._wall_verdict and _walls, view only). -- --list=FILE writes the hidden cases.
## 1. _wall_verdict (short and curl, separately) on hand-made loops (a full circle; a half circle of radius 40; a three-quarter curl of radius 10; one
##    closed edge of 12 px; two stretches of which the longer wins).
## 2. Both packs, every region, levels 0-2, walls 1-3, with TownPlan.wall_probe set: short and curl worked out again here from
##    the probe's loop and open, masonry taken from the probe, draw = not short and not (curl and masonry) equals the probe's
##    draw; no ring of the Rome pack and no palisade is hidden unless it is short; a loop with no open edge is drawn; where the ring is not drawn the plan
##    holds none of its pieces. The ring's pieces are told from the fort's and the citadel's by place: a gate or tower item of
##    the kit standing on a vertex of the loop (the ring puts them on its vertices; the citadel stands inside the loop, a
##    fort or star fort outside it), and a curtain run of the ring's own kind (a star fort's is kind star) with a point on an edge of the loop.
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
var fails := 0


func _chk(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)


func _circle(n: int, r: float) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in n:
		p.append(Vector2(cos(TAU * i / n), sin(TAU * i / n)) * r)
	return p


func _op(s: String) -> PackedByteArray:
	var a := PackedByteArray()
	for ch in s:
		a.append(1 if ch == "1" else 0)
	return a


## The rule again: [short, curl] of the longest closed stretch (first on a tie): len < 30; share < 0.70 and bend < 20.
func _again(loop: PackedVector2Array, open: PackedByteArray) -> Array:
	var n := loop.size()
	if n == 0 or not open.has(1):
		return [false, false]
	var perim := 0.0
	for e in n:
		perim += loop[e].distance_to(loop[(e + 1) % n])
	var best := 0.0
	var be := 0
	for e in n:
		if open[e] == 0 and open[(e + n - 1) % n] == 1:
			var l := 0.0
			var k := 0
			while open[(e + k) % n] == 0:
				l += loop[(e + k) % n].distance_to(loop[(e + k + 1) % n])
				k += 1
			if l > best:
				best = l
				be = k
	if be == 0:
		return [true, false]
	var bend := best / (float(be) * TAU / float(n))
	return [best < 30.0, best / perim < 0.70 and bend < 20.0]


func _on_vertex(p: Vector2, loop: PackedVector2Array) -> bool:
	for v in loop:
		if p.distance_to(v) < 0.5:
			return true
	return false


func _on_edge(p: Vector2, loop: PackedVector2Array) -> bool:
	var n := loop.size()
	for e in n:
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, loop[e], loop[(e + 1) % n])) < 0.5:
			return true
	return false


func _initialize() -> void:
	var list_out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--list="):
			list_out = a.get_slice("=", 1)
	# 1. hand-made loops
	var c := _circle(36, 40.0)
	var v: Dictionary = TownPlan._wall_verdict(c, _op("0".repeat(36)))
	_chk(not bool(v.get("short", true)) and not bool(v.get("curl", true)), "a full circle (no open edge) is drawn")
	var half := _op("0".repeat(18) + "1".repeat(18))
	v = TownPlan._wall_verdict(c, half)
	_chk(not bool(v.get("short", true)) and not bool(v.get("curl", true)) and int(v.get("edges", 0)) == 18 and int(v.get("first", -1)) == 0, "a half circle of radius 40 is drawn (share 0.5, bend 40): %s" % [v])
	var c10 := _circle(36, 10.0)
	v = TownPlan._wall_verdict(c10, _op("0".repeat(27) + "1".repeat(9)))
	_chk(not bool(v.get("short", true)) and not bool(v.get("curl", true)) and absf(float(v.get("bend", 0.0)) - 10.0) < 0.1 and absf(float(v.get("share", 0.0)) - 0.75) < 0.01, "a three-quarter curl of radius 10 (len 47, share 0.75, bend 10) is drawn: share is enough: %s" % [v])
	v = TownPlan._wall_verdict(c10, _op("0".repeat(18) + "1".repeat(18)))
	_chk(not bool(v.get("short", true)) and bool(v.get("curl", false)), "a half curl of radius 10 (len 31, share 0.5, bend 10) is a curl and not short: %s" % [v])
	var sq := PackedVector2Array([Vector2(0, 0), Vector2(12, 0), Vector2(12, 50), Vector2(0, 50), Vector2(-40, 50), Vector2(-40, 0)])
	v = TownPlan._wall_verdict(sq, _op("011111"))
	_chk(bool(v.get("short", false)) and bool(v.get("curl", false)) and absf(float(v.get("len", 0.0)) - 12.0) < 0.01 and int(v.get("edges", 0)) == 1 and int(v.get("first", -1)) == 0, "one closed edge of 12 px is short (len < 30) and a curl: %s" % [v])
	var two := _circle(36, 40.0)
	v = TownPlan._wall_verdict(two, _op("00" + "1" + "000000000000" + "1" + "000" + "1".repeat(17)))
	_chk(not bool(v.get("short", true)) and not bool(v.get("curl", true)) and int(v.get("first", -1)) == 3 and int(v.get("edges", 0)) == 12, "two stretches (2 and 12 edges): the longer wins: %s" % [v])
	v = TownPlan._wall_verdict(two, _op("0001000100" + "1".repeat(26)))
	_chk(int(v.get("first", -1)) == 0 and int(v.get("edges", 0)) == 3, "on a tie the first in loop order wins: %s" % [v])
	v = TownPlan._wall_verdict(two, _op("0011111111" + "1".repeat(24) + "00"))
	_chk(int(v.get("first", -1)) == 34 and int(v.get("edges", 0)) == 4, "a stretch may wrap past vertex 0: %s" % [v])
	# 2. the plans
	var cases := 0
	var hidden := 0
	var lines: PackedStringArray = []
	for pack in ["west", "rome"]:
		PackView.use_pack(pack)
		var st: Dictionary = CState.new_campaign("T", 3, [], {}, [], pack)
		for r in CData.region_count():
			var key := str(CData.REGIONS[r]["key"])
			for lvl in 3:
				for walls in range(1, 4):
					st["regions"][r]["level"] = lvl
					var got := false
					for sl in st["regions"][r]["slots"]:
						if int(sl[0]) == CData.WALLS:
							sl[1] = walls
							got = true
					if not got:
						st["regions"][r]["slots"].append([CData.WALLS, walls])
					TownPlan.wall_probe = []
					var pl: Dictionary = TownPlan.plan(st, r, true)
					var pr: Array = TownPlan.wall_probe
					TownPlan.wall_probe = null
					var tag := "%s %s L%d W%d" % [pack, key, lvl, walls]
					for d in pr:
						cases += 1
						var loop: PackedVector2Array = d["loop"]
						var op: PackedByteArray = d["open"]
						var draw: bool = bool(d.get("draw", true))
						var sc: Array = _again(loop, op)
						var masonry: bool = bool(d.get("masonry", false))
						_chk(bool(d.get("short", false)) == sc[0] and bool(d.get("curl", false)) == sc[1], "%s: short and curl worked out here equal the probe's" % tag)
						_chk((not sc[0] and not (sc[1] and masonry)) == draw, "%s: draw is not short and not (curl and masonry) (%s)" % [tag, draw])
						if not op.has(1):
							_chk(draw, "%s: a loop with no open edge is drawn" % tag)
						if not draw and (pack == "rome" or str(d.get("kind", "")) == "pal"):
							_chk(sc[0], "%s: a Rome ring or a palisade is hidden only when short" % tag)
						if draw:
							continue
						hidden += 1
						var vd: Dictionary = TownPlan._wall_verdict(loop, op)
						lines.append("%s %s len=%.2f share=%.4f bend=%.2f" % [tag, str(d.get("kind", "")), float(vd["len"]), float(vd["share"]), float(vd["bend"])])
						for it in pl.get("walls", []):
							var nm := str(it[1])
							if (nm.ends_with("_gate") or nm.ends_with("_tower") or nm.ends_with("_post") or nm.ends_with("_point") or nm == "baluarte") and _on_vertex(it[0] as Vector2, loop):
								_chk(false, "%s: a ring piece %s stands on the loop of a ring that is not drawn" % [tag, nm])
						for w in pl.get("wrings", []):
							if str(w.get("kind", "")) != str(d.get("kind", "")):
								continue   # a star fort's or a sea wall's ring is not this ring
							for run in (w["runs"] as Array):
								for pt in (run as PackedVector2Array):
									if _on_edge(pt, loop):
										_chk(false, "%s: a curtain run of kind %s lies on the loop of a ring that is not drawn" % [tag, str(w.get("kind", ""))])
										break
	print("town_wall_rule_test: %d rings, %d not drawn" % [cases, hidden])
	if list_out != "":
		var f := FileAccess.open(list_out, FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(lines) + "\n")
			f.close()
	TownPlan.wall_probe = null
	_chk(cases > 600, "enough rings were probed (%d)" % cases)
	print("RESULT: PASS" if fails == 0 else "RESULT: FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
