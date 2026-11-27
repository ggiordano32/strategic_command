extends SceneTree
## One line for every region, town level 0-2 and walls 1-3 of both packs: the wall rings of the town plan (kind, number
## of runs, each run's length in px), the number of towers and gates of the plan's wall items. Used to compare the
## walls before and after a change:  godot --headless --path . -s tests/town_wall_dump.gd -- --out=FILE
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
					var pl := TownPlan.plan(st, r, true)
					var rings: PackedStringArray = []
					for w in pl.get("wrings", []):
						var lens: PackedStringArray = []
						for run in (w["runs"] as Array):
							var plen := 0.0
							var pts: PackedVector2Array = run
							for i in range(1, pts.size()):
								plen += pts[i].distance_to(pts[i - 1])
							lens.append(str(int(round(plen))))
						rings.append("%s:%d[%s]" % [w["kind"], lens.size(), ",".join(lens)])
					var tw := 0
					var gt := 0
					for it in pl.get("walls", []):
						if str(it[1]).ends_with("_gate"):
							gt += 1
						else:
							tw += 1
					lines.append("%s %s L%d W%d | %s | towers %d gates %d" % [pack, key, lvl, walls, " ".join(rings), tw, gt])
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
		f.close()
	print("town_wall_dump lines=", lines.size())
	quit(0)
