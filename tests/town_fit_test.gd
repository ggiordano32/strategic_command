extends SceneTree
## Towns in their land (layout, view only): over every town of both packs, at every level 0-2, wall level 0-3 and the
## shipyard / market states the plan can show,
##  F1  no piece's footprint has a corner over water except the harbour kit's pieces and the named landmark exceptions;
##  F2  every wall ring vertex (and star parade) lies on land with a 2 m margin; towers and gates too;
##  F3  the farmsteads are on land, off the footprint, listed in plan["farms"], and do not widen the tap target
##      (half_w / top / bottom are those of the plan without them);
##  F4  fields lie on land, carry a crop;
##  F7  the pieces' share of the land within two footprint radii (worst ten printed, none over 0.35 under --strict).
##   godot --headless --path . -s tests/town_fit_test.gd -- [--pack=west|rome] [--report] [--strict]
## --report prints the tables (violations by town and by kind). Without --strict F7 is only reported.
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
const K := 1.2
## Pieces that belong at the waterline (harbour kit) and the named exceptions (the reason beside each).
const WATER_OK := {
	"quay": "harbour", "pier": "harbour", "crane": "harbour", "slipway": "harbour", "shed": "harbour", "hullframe": "harbour",
	"rowboat": "harbour", "canoe": "harbour", "careened": "harbour: a hulk careened on the beach", "lighthouse": "harbour: on its mole",
	"cothon": "Carthago's war harbour basin", "ulua": "San Juan de Ulua stands on its reef in the bay (history)",
	"stilt_house": "Miskito stilt houses stand in the shallows", "hull": "harbour",
}
const WALL_PIECES := ["pal_gate", "pal_post", "stone_gate", "stone_tower", "bast_gate", "bast_point", "baluarte", "rome_gate", "rome_tower"]
const NOFOOT := ["orange", "palm_a", "palm_b", "tree_b1", "tree_b2", "camp_flag", "flagpole", "well", "stela", "totem", "rack"]
var only := ""
var report := false
var strict := false
var _land := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			only = a.get_slice("=", 1)
		elif a == "--report":
			report = true
		elif a == "--strict":
			strict = true
	var tot := {"f1": 0, "f1_occ": 0, "rv": 0, "rv_wet": 0, "farms": 0, "fields": 0, "plans": 0, "tap": 0, "f4": 0, "farm_bad": 0}
	var by_town := {}
	var f5 := [0, 0]            # roads reaching a town / ending on a street or a gate
	var lv_f := [0, 0, 0]
	var lv_fm := [0, 0, 0]
	var lv_n := [0, 0, 0]
	var no_farm := []
	var by_kind := {}
	var f7 := []
	var ms := 0.0
	for pack in ["west", "rome"]:
		if only != "" and only != pack:
			continue
		PackView.use_pack(pack)
		var st: Dictionary = CState.new_campaign("T", 3, [], {}, [], pack)
		for r in CData.region_count():
			var key := str(CData.REGIONS[r]["key"])
			var seen := {}
			var rseen := {}
			var worst_area := 0.0
			var combos: Array = []
			for lvl in 3:
				for walls in 4:
					for ym in [[0, 0], [1, 0], [3, 2]]:
						combos.append([lvl, walls, ym[0], ym[1]])
			for cb in combos:
				_setup(st, r, int(cb[0]), int(cb[1]), int(cb[2]), int(cb[3]))
				var t0 := Time.get_ticks_usec()
				var pl := TownPlan.plan(st, r, true)
				ms += float(Time.get_ticks_usec() - t0) / 1000.0
				tot["plans"] += 1
				var tag := "%d/%d/%d" % [cb[0], cb[1], cb[2]]
				var farms: Array = pl.get("farms", [])
				for it in pl["items"]:
					var ii: Array = it
					var nm := str(ii[1])
					if WATER_OK.has(nm) or nm.begins_with("ship_") or nm.begins_with("camp_") or NOFOOT.has(nm):
						continue
					var pd := TownPlan.pd_of(nm)
					if pd.is_empty():
						continue
					var wet := _wet_corner(ii[0], pd, int(ii[2]), 0.0)
					if not wet and WALL_PIECES.has(nm):
						wet = _wet_corner(ii[0], pd, int(ii[2]), 2.0 * K)
					if wet:
						tot["f1_occ"] += 1
						var k := "%s|%s|%d,%d" % [key, nm, int((ii[0] as Vector2).x), int((ii[0] as Vector2).y)]
						if not seen.has(k):
							seen[k] = true
							tot["f1"] += 1
							by_town[key] = int(by_town.get(key, 0)) + 1
							var kk := nm if not WALL_PIECES.has(nm) else "wall piece (" + nm + ")"
							by_kind[kk] = int(by_kind.get(kk, 0)) + 1
				for ring in pl["wrings"]:
					var rd: Dictionary = ring
					var polys: Array = []
					for run in rd["runs"]:
						polys.append(run)
					if rd.has("parade"):
						polys.append(rd["parade"])
					for poly in polys:
						for v in poly as PackedVector2Array:
							var d := TownPlan.depth(v)
							if d < 2.0 * K - 0.01:
								var k2 := "%s|%d,%d" % [key, int(v.x), int(v.y)]
								if not rseen.has(k2):
									rseen[k2] = true
									tot["rv"] += 1
									if d < 0.0:
										tot["rv_wet"] += 1
									by_town[key + " (ring)"] = int(by_town.get(key + " (ring)", 0)) + 1
				tot["farms"] += farms.size()
				for fp in farms:
					var fv: Vector2 = fp
					if TownPlan.depth(fv) < 2.0 * K - 0.01:
						tot["farm_bad"] += 1
				var core: Array = []
				for it2 in pl["items"]:
					if not farms.has((it2 as Array)[0]):
						core.append(it2)
				var cbx := TownPlan._box_of(core, pl["c"])
				if absf(float(pl["half_w"]) - float(cbx[0])) > 0.01 or absf(float(pl["top"]) - float(cbx[1])) > 0.01 or absf(float(pl["bottom"]) - float(cbx[2])) > 0.01:
					tot["tap"] += 1
					print("FAIL tap box widened by farms: ", key, " ", tag)
				lv_n[int(cb[0])] += 1
				lv_fm[int(cb[0])] += farms.size()
				if int(cb[0]) == 2 and farms.is_empty() and int(cb[1]) == 0 and int(cb[2]) == 0:
					no_farm.append(pack + "/" + key)
				if int(cb[1]) == int(OS.get_environment("F5W") if OS.get_environment("F5W") != "" else "0") or (OS.get_environment("F5W") == "" and int(cb[1]) == 3):
					_roads_f5(pl, r, f5)
				var fl: Array = pl["fields"]
				lv_f[int(cb[0])] += fl.size()
				tot["fields"] += fl.size()
				for i in fl.size():
					var fd: Dictionary = fl[i]
					var bad := not fd.has("crop")
					for q in fd["quad"] as PackedVector2Array:
						if TownPlan.depth(q) < 0.0:
							bad = true
					if bad:
						tot["f4"] += 1
				worst_area = maxf(worst_area, _area_ratio(pl, r))
			f7.append([worst_area, pack + "/" + key])
	f7.sort_custom(func(a, b): return a[0] > b[0])
	print("plans ", tot["plans"], " plan ms total ", snappedf(ms, 0.1), " mean ", snappedf(ms / maxf(1.0, float(tot["plans"])), 0.01))
	print("F1 pieces over water: ", tot["f1"], " (occurrences ", tot["f1_occ"], ")")
	print("F2 ring/base vertices within 2 m of or over water: ", tot["rv"], " (over water ", tot["rv_wet"], ")")
	print("F3 farmsteads (summed over plans): ", tot["farms"], " bad ", tot["farm_bad"], " tap widened ", tot["tap"])
	print("F4 fields (summed over plans): ", tot["fields"], " bad ", tot["f4"])
	var top10 := []
	for i in mini(10, f7.size()):
		top10.append("%s %.2f" % [f7[i][1], f7[i][0]])
	print("F4 mean fields per plan by level 0/1/2: ", snappedf(float(lv_f[0]) / maxf(1.0, float(lv_n[0])), 0.1), " ", snappedf(float(lv_f[1]) / maxf(1.0, float(lv_n[1])), 0.1), " ", snappedf(float(lv_f[2]) / maxf(1.0, float(lv_n[2])), 0.1))
	print("F3 mean farmsteads per plan by level 0/1/2: ", snappedf(float(lv_fm[0]) / maxf(1.0, float(lv_n[0])), 0.01), " ", snappedf(float(lv_fm[1]) / maxf(1.0, float(lv_n[1])), 0.01), " ", snappedf(float(lv_fm[2]) / maxf(1.0, float(lv_n[2])), 0.01), "; towns with none at level 2: ", no_farm.size())
	print("F5 roads reaching a town (plans with walls 0 and 3): ", f5[0], " ending on a street or a gate: ", f5[1])
	print("F7 worst ten: ", ", ".join(PackedStringArray(top10)))
	if report:
		var ks := by_town.keys()
		ks.sort_custom(func(a, b): return int(by_town[a]) > int(by_town[b]))
		print("by town:")
		for k in ks:
			print("  ", k, " ", by_town[k])
		print("by kind:")
		var kk2 := by_kind.keys()
		kk2.sort_custom(func(a, b): return int(by_kind[a]) > int(by_kind[b]))
		for k in kk2:
			print("  ", k, " ", by_kind[k])
	var fails := int(tot["f1"]) + int(tot["rv"]) + int(tot["farm_bad"]) + int(tot["tap"]) + int(tot["f4"])
	if strict and not f7.is_empty() and float(f7[0][0]) > 0.35:
		fails += 1
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails > 0 else 0)


## F5: the roads that reach the town (a polyline within 0.9 radii of the centre, running out past 1.5 radii; one per bearing) and how many have a
## track that ends on a street of the plan (within 3 m) or at a gate. Without plan["tracks"] the painter's own rule stands in (up to two tracks to the
## nearest road points, each ending 0.3 radii from the centre).
func _roads_f5(pl: Dictionary, r: int, acc: Array) -> void:
	var s := TownPlan.site(r, true)
	var c: Vector2 = s["c"]
	var rm := 0.0
	for v in s["rad"] as PackedFloat32Array:
		rm = maxf(rm, v)
	TownPlan._lines()
	var ours: Array = pl.get("tracks", [])
	if not pl.has("tracks"):
		var best: Array = []
		for ln in TownPlan._roads_c:
			var bd := 1e9
			var bp := Vector2.ZERO
			for p in ln as PackedVector2Array:
				var dd := p.distance_to(c)
				if dd > rm * 0.6 and dd < bd:
					bd = dd
					bp = p
			if bd < rm * 3.2:
				best.append([bd, bp])
		best.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
		var picked: Array = []
		for b in best:
			var dv: Vector2 = ((b[1] as Vector2) - c).normalized()
			var fine := true
			for q in picked:
				if dv.dot(q as Vector2) > 0.6:
					fine = false
			if fine:
				picked.append(dv)
				ours.append(PackedVector2Array([c + dv * rm * 3.0, c + dv * rm * 0.3]))
			if picked.size() >= 2:
				break
	var dirs: Array = []
	for ln2 in TownPlan._near_lines(TownPlan._roads_c, c, rm * 3.4):
		var pl2: PackedVector2Array = ln2
		var bd2 := 1e9
		var bi := -1
		for i in pl2.size():
			if pl2[i].distance_to(c) < bd2:
				bd2 = pl2[i].distance_to(c)
				bi = i
		if bd2 > rm * 0.9:
			continue
		for dr in [1, -1]:
			var i2 := bi
			var far := Vector2.ZERO
			var n := 0
			while i2 >= 0 and i2 < pl2.size() and pl2[i2].distance_to(c) <= 3.4 * rm:
				far = pl2[i2]
				i2 += dr
				n += 1
			if n < 3 or far.distance_to(c) < rm * 1.5:
				continue
			var bearing := (far - c).normalized()
			var dup := false
			for q2 in dirs:
				if bearing.dot(q2 as Vector2) > 0.82:
					dup = true
			if dup:
				continue
			dirs.append(bearing)
			acc[0] += 1
			# a track that starts on this road's outer end ...
			for t in ours:
				var tl: PackedVector2Array = t
				if tl.size() < 2:
					continue
				var onroad := false
				for q3 in tl:
					if TownPlan._near_line(pl2, q3, 3.0) and q3.distance_to(c) > rm * 1.2:
						onroad = true
						break
				if not onroad and not pl.has("tracks"):
					onroad = ((tl[0] - c).normalized()).dot(bearing) > 0.8
				if not onroad:
					continue
				# ... and ends on a street (within 3 m) or at a gate
				var e: Vector2 = tl[tl.size() - 1]
				var good := false
				for st in pl["streets"]:
					if TownPlan._near_line(st, e, 3.0 * K):
						good = true
				for w in pl["walls"]:
					if str((w as Array)[1]).ends_with("_gate") and e.distance_to((w as Array)[0] as Vector2) < 3.0 * K:
						good = true
				if good:
					acc[1] += 1
					break


func _setup(st: Dictionary, r: int, lvl: int, walls: int, yard: int, market: int) -> void:
	var rs: Dictionary = st["regions"][r]
	rs["level"] = lvl
	for pr in [[CData.WALLS, walls], [CData.SHIPYARD, yard], [CData.MARKET, market]]:
		var found := false
		for sl in rs["slots"]:
			if int(sl[0]) == int(pr[0]):
				sl[1] = int(pr[1])
				found = true
		if not found:
			(rs["slots"] as Array).append([int(pr[0]), int(pr[1])])


## True when a corner of the piece's footprint (rotated by its yaw) is under `margin` px of land depth.
func _wet_corner(p: Vector2, pd: Array, yaw: int, margin: float) -> bool:
	var hw := float(pd[1]) * K
	var hd := float(pd[2]) * K
	if hw <= 0.0:
		hw = float(pd[0]) * K
		hd = hw
	var ang := -float(yaw) * PI * 0.25
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var q := p + Vector2(float(sx) * hw, float(sy) * hd).rotated(ang)
			if TownPlan.depth(q) < margin:
				return true
	return false


## The pieces' area over the land's area within two footprint radii of the centre, on this town's side of the half way lines.
func _area_ratio(pl: Dictionary, r: int) -> float:
	var s := TownPlan.site(r, true)
	var c: Vector2 = s["c"]
	var rm := 0.0
	for v in s["rad"] as PackedFloat32Array:
		rm = maxf(rm, v)
	var step := 3.0
	var land := 0
	var lk := CData.pack + str(r)
	if _land.has(lk):
		land = _land[lk]
	else:
		var neigh := TownPlan._neighbours(true)
		var near: Array = []
		for k in neigh.size():
			if k != r and (neigh[k] as Vector2).distance_to(c) < 5.0 * rm + 60.0:
				near.append(neigh[k])
		var n := int(2.0 * rm / step)
		for iy in range(-n, n + 1):
			for ix in range(-n, n + 1):
				var q := c + Vector2(float(ix), float(iy)) * step
				if q.distance_to(c) > 2.0 * rm or TownPlan.depth(q) < 0.0:
					continue
				var mine := true
				for o in near:
					if q.distance_to(o as Vector2) < q.distance_to(c):
						mine = false
						break
				if mine:
					land += 1
		_land[lk] = land
	if land == 0:
		return 0.0
	var area := 0.0
	for it in pl["items"]:
		var ii: Array = it
		var p: Vector2 = ii[0]
		if p.distance_to(c) > 2.0 * rm:
			continue
		area += TownPlan._piece_area(str(ii[1]))
	return area / (float(land) * step * step)
