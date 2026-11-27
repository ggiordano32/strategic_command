extends SceneTree
## Measurement: the closed stretches of every town's wall loop (TownPlan.wall_probe). -- --out=FILE
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")

func _initialize() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
	var lines: PackedStringArray = []
	var noopen := 0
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
					var pl := TownPlan.plan(st, r, true)
					var pr: Array = TownPlan.wall_probe
					TownPlan.wall_probe = null
					if pr.is_empty():
						continue
					var d: Dictionary = pr[0]
					var loop: PackedVector2Array = d["loop"]
					var op: PackedByteArray = d["open"]
					var c: Vector2 = d["c"]
					var n := loop.size()
					var perim := 0.0
					var closed := 0.0
					var el := PackedFloat32Array()
					for e in n:
						var l := loop[e].distance_to(loop[(e + 1) % n])
						el.append(l)
						perim += l
						if op[e] == 0:
							closed += l
					var rmean := 0.0
					var rmin := 1e9
					for v in loop:
						var rr := v.distance_to(c)
						rmean += rr / float(n)
						rmin = minf(rmin, rr)
					var sts: PackedStringArray = []
					var gate := -1
					if not op.has(1):
						noopen += 1
						sts.append("%d:%d" % [n, int(round(perim))])
						gate = 0
					else:
						var k := 0
						for e in n:
							if op[e] != 0 or op[(e + n - 1) % n] == 0:
								continue
							var cnt := 0
							var ln := 0.0
							while cnt < n and op[(e + cnt) % n] == 0:
								ln += el[(e + cnt) % n]
								cnt += 1
							sts.append("%d:%d" % [cnt, int(round(ln))])
							# the gate stands at vertex 0: inside this stretch when vertex 0 is not at its ends
							var rel := (n - e) % n
							if op[0] == 0 and op[n - 1] == 0 and rel > 0 and rel < cnt:
								gate = k
							k += 1
					var tw := (pl.get("walls", []) as Array).size()
					lines.append("%s %s L%d W%d %s N=%d perim=%d closed=%d frac=%d%% rmean=%d rmin=%d st=[%s] gate=%d towers=%d" % [pack, key, lvl, walls, d["kind"], n, int(round(perim)), int(round(closed)), int(round(100.0 * closed / perim)), int(round(rmean)), int(round(rmin)), ", ".join(sts), gate, tw])
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("stretches lines=", lines.size(), " noopen=", noopen)
	quit(0)
