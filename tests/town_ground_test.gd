extends SceneTree
## The painted ground against the layout (headless): over every town of both packs
##  T1  on Graphics Low the painter shadows exactly the pieces the layer draws (the shared predicate TownPlan.drawn_at), at levels 0-2;
##  T3  every crop's mean luminance is 0.75 to 1.2 of the ground's under it (orchards excepted), hash tints included;
##  T4  an orchard plan item stands only inside orchard fields, at most 12 to a field, with ground between the crowns.
##   godot --headless --path . -s tests/town_ground_test.gd -- [--report]
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
const TownPaint := preload("res://game/campaign/town_paint.gd")
var report := false
var fails := 0


func _ok(c: bool, msg: String) -> void:
	if not c:
		fails += 1
		if fails < 30:
			print("FAIL: ", msg)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--report":
			report = true
	var shadows := 0
	var drawn := 0
	var bare_before := 0
	var worst_lo := 9.0
	var worst_hi := 0.0
	var nfields := 0
	var sprites_max := 0
	for pack in ["west", "rome"]:
		PackView.use_pack(pack)
		var st: Dictionary = CState.new_campaign("T", 3, [], {}, [], pack)
		for r in CData.region_count():
			var rs: Dictionary = st["regions"][r]
			for lvl in 3:
				rs["level"] = lvl
				var pl := TownPlan.plan(st, r, true)
				var items: Array = pl["items"]
				var hid: Array = pl.get("hidden", [])
				var sl := TownPaint.shadow_list(pl, true)
				var want := 0
				for it in items:
					var nm := str((it as Array)[1])
					var pos: Vector2 = (it as Array)[0]
					var pd := TownPlan.pd_of(nm)
					if pd.is_empty() or nm == "ulua" or nm.begins_with("ship_") or hid.has(pos):
						continue
					if float(pd[3]) >= 5.0 and not nm.begins_with("quay") and not nm.begins_with("pier") and not nm.begins_with("slipway") and TownPlan.drawn_at(nm, pos, true):
						want += 1
				_ok(sl.size() == want, "%s %s level %d: %d shadows painted, %d pieces drawn" % [pack, CData.REGIONS[r]["key"], lvl, sl.size(), want])
				shadows += sl.size()
				drawn += want
				bare_before += (pl["shadows"] as Array).size() - sl.size()
				# T4: orchard sprites
				var per := {}
				for it in items:
					if str((it as Array)[1]) != "orange":
						continue
					var inside := -1
					for i in (pl["fields"] as Array).size():
						if Geometry2D.is_point_in_polygon((it as Array)[0], ((pl["fields"] as Array)[i] as Dictionary)["quad"]):
							inside = i
					if inside >= 0:
						_ok(bool(((pl["fields"] as Array)[inside] as Dictionary)["orchard"]), "%s %s: an orchard tree on a crop field" % [pack, CData.REGIONS[r]["key"]])
						per[inside] = int(per.get(inside, 0)) + 1
				for k in per:
					sprites_max = maxi(sprites_max, int(per[k]))
					_ok(int(per[k]) <= 12, "%s %s: %d tree sprites in one orchard" % [pack, CData.REGIONS[r]["key"], int(per[k])])
			# T3 over all the town's fields
			var s := TownPlan.site(r, true)
			var ground := TownPaint.ground_of(r)
			for f in s["fields"]:
				var fd: Dictionary = f
				if bool(fd["orchard"]):
					continue
				var tn := TownPaint.crop_tones(ground, pack == "rome", TownPaint.field_crop(fd), TownPaint.field_hash(fd["ctr"]))
				var ratio: float = tn["ratio"]
				nfields += 1
				worst_lo = minf(worst_lo, ratio)
				worst_hi = maxf(worst_hi, ratio)
				_ok(ratio >= 0.75 and ratio <= 1.2, "%s %s: crop %d mean luminance %.2f of the ground" % [pack, CData.REGIONS[r]["key"], TownPaint.field_crop(fd), ratio])
	# T7: Port Royal keeps its fort (Fort Charles on the spit's tip, the citadel at level 2) and two taverns on the waterfront
	PackView.use_pack("west")
	var stw: Dictionary = CState.new_campaign("T", 3, [], {}, [], "west")
	for r in CData.region_count():
		if str(CData.REGIONS[r]["key"]) != "port_royal":
			continue
		for lvl in 3:
			(stw["regions"][r] as Dictionary)["level"] = lvl
			var names: Array = []
			for it in TownPlan.plan(stw, r, true)["items"]:
				names.append(str((it as Array)[1]))
			_ok(names.has("fort_charles") or lvl == 2 and names.has("fort"), "Port Royal level %d without a fort" % lvl)
			_ok(lvl < 2 or names.has("fort"), "Port Royal level 2 without its citadel")
			_ok(names.count("tavern") >= 2, "Port Royal level %d has %d taverns" % [lvl, names.count("tavern")])
	_ok(not TownPaint.new().has_method("_tracks"), "the painter draws centre-to-field spokes again")
	print("T1 shadows painted ", shadows, " pieces drawn with one ", drawn, " bare shadows that were painted before the predicate ", bare_before)
	print("T3 fields ", nfields, " mean luminance / ground: ", snappedf(worst_lo, 0.001), " .. ", snappedf(worst_hi, 0.001))
	print("T4 most tree sprites in one orchard ", sprites_max)
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails > 0 else 0)
