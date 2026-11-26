extends SceneTree
## The towns' ground tiles (windowed; headless skips: the atlas is a viewport): a tile for every town of the pack, no texel
## painted over water beyond the quay's width, every tile painted, and a repaint touches one tile (its paint count moves,
## the others' texels and counts do not).
##   godot --path . --resolution 1600x900 -s tests/town_paint_test.gd -- [--pack=west|rome|both]
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
const QUAY_PX := 6.0
var packs: Array = ["west", "rome"]
var pi_ := 0
var cs
var frame := 0
var fails := 0
var phase := 0
var before_paints := {}
var before_img: Image = null
var changed := -1
var entries: Array = []

func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP: needs a window (the atlas is a viewport texture)")
		print("RESULT: PASS")
		quit(0)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack=") and a.get_slice("=", 1) != "both":
			packs = [a.get_slice("=", 1)]
	_open()

func _open() -> void:
	FogView.all_seeing = true
	MapView.load_view_pref()
	MapView.set_style("table", false)
	MapView.set_terrain_view(true, false)
	var pack: String = packs[pi_]
	PackView.use_pack(pack)
	var humans: Array = [CData.faction_index("england" if pack == "west" else "rome")]
	var st: Dictionary = CState.new_campaign("Z", 3, humans, {}, [], pack)
	st["humans"] = humans
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "paint_test")
	root.add_child(cs)
	frame = 0
	phase = 0

func _ok(c: bool, msg: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", msg)

func _process(_d: float) -> bool:
	frame += 1
	if frame < 20:
		return false
	var tl = cs.town_layer
	var p = tl._paint
	if p == null or p.busy():
		return false
	if phase == 0:
		if frame < 40:
			return false
		var plans: Dictionary = tl._plans
		var n_tiles := 0
		var over := 0
		var empty := 0
		var img: Image = p.atlas_texture().get_image()
		for r in plans:
			var t: Dictionary = p.tile_of(int(r))
			_ok(not t.is_empty(), "region %d has no tile" % int(r))
			if t.is_empty():
				continue
			n_tiles += 1
			var px: Rect2i = t["px"]
			var rc: Rect2 = t["rect"]
			var any := false
			for y in range(px.position.y, px.end.y, 2):
				for x in range(px.position.x, px.end.x, 2):
					var a := img.get_pixel(x, y).a
					if a > 0.03:
						any = true
						var wp := rc.position + Vector2(float(x - px.position.x) + 0.5, float(y - px.position.y) + 0.5) / Vector2(float(t["sx"]), float(t["sy"]))
						if TownPlan.depth_f(wp) < -QUAY_PX:
							over += 1
			if not any:
				empty += 1
		_ok(over == 0, "%d texels painted over water" % over)
		_ok(empty == 0, "%d tiles empty" % empty)
		print("%s: %d plans, %d tiles, atlas %s, %s" % [packs[pi_], plans.size(), n_tiles, str(p.atlas_size), str(p.stats())])
		# a repaint: change one town's plan and bake again
		entries = []
		for r in CData.region_count():
			if plans.has(r):
				entries.append([plans[r], TownPlan.site(r, tl._grid), r])
		changed = int((entries[entries.size() / 2] as Array)[2])
		var plan2: Dictionary = (entries[entries.size() / 2][0] as Dictionary).duplicate(true)
		plan2["lvl"] = int(plan2["lvl"]) + 1
		(entries[entries.size() / 2] as Array)[0] = plan2
		before_paints = (p.paints as Dictionary).duplicate()
		before_img = img
		p.bake(entries, MapView.road_lines())
		_ok(p.busy(), "no tile queued for a changed plan")
		phase = 1
		frame = 20
		return false
	if phase == 1:
		if frame < 26:
			return false
		var moved: Array = []
		for r in p.paints:
			if int(p.paints[r]) != int(before_paints.get(r, 0)):
				moved.append(r)
		_ok(moved == [changed], "repaint touched %s, wanted [%d]" % [str(moved), changed])
		var img2: Image = p.atlas_texture().get_image()
		var diff_other := 0
		for r in p.paints:
			if int(r) == changed:
				continue
			var px: Rect2i = p.tile_of(int(r))["px"]
			for y in range(px.position.y, px.end.y, 5):
				for x in range(px.position.x, px.end.x, 5):
					if img2.get_pixel(x, y) != before_img.get_pixel(x, y):
						diff_other += 1
		_ok(diff_other == 0, "%d texels of other tiles changed" % diff_other)
		# the layout under pressure: the atlas allowed half the height it needs, the largest tiles go coarser, never the smallest
		var need: int = p.atlas_size.y
		p.max_h = need * 6 / 10
		p._sig = []
		p.bake(entries, MapView.road_lines())
		_ok(p.atlas_size.y <= p.max_h + 8, "squeezed atlas %s over %d" % [str(p.atlas_size), p.max_h])
		_ok(p.coarse > 0, "nothing went coarser under pressure")
		var smallest := 1e9
		var small_scale := 0.0
		var biggest_scale := 0.0
		for r in p.paints:
			var t2: Dictionary = p.tile_of(int(r))
			var ar: float = (t2["rect"] as Rect2).get_area()
			if ar < smallest:
				smallest = ar
				small_scale = float(t2["scale"])
			biggest_scale = maxf(biggest_scale, float(t2["scale"]))
		_ok(small_scale <= p.best_px + 0.001, "the smallest tile went coarser (%f)" % small_scale)
		_ok(biggest_scale > p.best_px, "no tile went coarser")
		pi_ += 1
		if pi_ < packs.size():
			cs.queue_free()
			_open()
			return false
		print("RESULT: ", "PASS" if fails == 0 else "FAIL")
		quit(0 if fails == 0 else 1)
	return false
