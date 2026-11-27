extends SceneTree
## A land battle knows its campaign region for the water's palette (campaign/cbattle.gd scenario "region", game/battle.gd,
## game/terrain_layer.gd water_for; docs/design/art_pipeline.md "How the place is chosen"). Windowed:
##   godot --path . --script res://tests/water_region_test.gd      (RESULT: PASS / FAIL)
## Per pack, regions whose water palette differs from the ground fallback (West: a silty one, a Main one; Rome: a ROME_NORTH
## one, a ROME_ROCKY one): the settlement and the field scenario the campaign builds carry the region's index (an int, no
## other key moved: the sim's own hash is the same with and without it); a Battle started on that scenario hands the region to
## its terrain layer, and the layer's water is the region's, the same battle without the key falls back; a battle with no
## region (a custom battle, a test scenario) keeps the fallback.

const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CRules := preload("res://campaign/crules.gd")
const CState := preload("res://campaign/cstate.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const TerrainLayer := preload("res://game/terrain_layer.gd")
const UiScale := preload("res://game/ui_scale.gd")
const UT := preload("res://sim/unit_types.gd")
const WaterLook := preload("res://game/water_look.gd")

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	UiScale.load_settings()
	ConfirmOrders.force = "off"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


## The region of pack `pack` whose water is `want` and differs from the ground fallback (-1 none).
func _find(want: String) -> int:
	for r in CData.REGIONS.size():
		var rd: Dictionary = CData.REGIONS[r]
		var pal := int(rd["ground"])
		var got := TerrainLayer.water_for(r, pal, WaterLook.SEA, false)
		if got == want and TerrainLayer.water_for(-1, pal, WaterLook.SEA, false) != want:
			return r
	return -1


func _army(st: Dictionary, f: int, c: int, rows: Array) -> Dictionary:
	var id := CRules.new_army_id(st, f)
	st["factions"][f]["next_army"] = int(st["factions"][f]["next_army"]) + 1
	var us: Array = []
	for t in rows:
		us.append({"t": t, "n": UT.size_of(UT.index_of(t))})
	var a := {"id": id, "f": f, "r": CGrid.region(c), "units": us, "from": -1, "moved": 0, "busy": 0}
	CState.place(a, c)
	CRules._insert_army(st, a)
	return CState.army(st, id)


func _near(c: int) -> int:
	for d in range(2, 9):
		for dy in range(-d, d + 1):
			for dx in range(-d, d + 1):
				var k := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c) + dy)
				if k >= 0 and CGrid.passable(k) and CGrid.cheb(k, c) == d and CGrid.region(k) == CGrid.region(c) and CGrid.site_region(k) < 0:
					return k
	return -1


## [state, settlement battle, field battle] in region r, both built with a human on faction 0's side.
func _battles(pack: String, r: int) -> Array:
	var rows := ["musketeers", "pikemen", "pikemen"] if pack == "west" else ["hastati", "hastati", "triarii"]
	var st := CState.new_campaign("t", 91, [0], {}, [], pack)
	st["armies"] = []
	var site := CGrid.site(r)
	var out: Array = [st]
	var d := _army(st, 1, site, rows)
	var a := _army(st, 0, _near(site), rows)
	out.append(CBattle.preview_battle(st, [a], [d], r))
	var site2 := _near(site)
	var d2 := _army(st, 1, site2, rows)
	var a2 := _army(st, 0, _near(site2) if _near(site2) != site2 else site, rows)
	out.append(CRules.start_field_battle(st, r, [a2], [d2]))
	return out


func _open(scn: Dictionary) -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	battle = Battle.new()
	battle.custom_scenario = scn
	battle.seed_value = 7
	battle.dive = false
	root.add_child(battle)
	await _f(4)


func _case(pack: String, want: String) -> void:
	var r := _find(want)
	_check(r >= 0, "%s: a region whose water is %s and not the fallback's" % [pack, want])
	if r < 0:
		return
	var key := str(CData.REGIONS[r]["key"])
	var bs := _battles(pack, r)
	var st: Dictionary = bs[0]
	for kind in ["settlement", "field"]:
		var b: Dictionary = bs[1] if kind == "settlement" else bs[2]
		var built := CBattle.build(st, b, 0)
		var scn: Dictionary = built["scenario"]
		var rr := int(b["r"])
		_check(scn.get("region", -1) is int and int(scn["region"]) == rr and rr == r, "%s %s (%s): the scenario carries region %d" % [pack, kind, key, r])
		_check(TerrainLayer.water_for(int(scn["region"]), int(scn["terrain"]["ground"]), WaterLook.SEA, false) == want, "... and its water is %s" % want)
		await _open(scn)
		_check(battle.terrain.region == r, "... the Battle hands the region to its terrain layer (%d)" % battle.terrain.region)
		var wet := battle.terrain.water_key != ""
		if wet:
			_check(battle.terrain.water_key == want, "... the drawn water is %s (%s)" % [want, battle.terrain.water_key])
		print("  %s %s: water drawn %s" % [pack, kind, str(wet)])
		var s3 := scn.duplicate(true)
		s3.erase("region")
		await _open(s3)
		_check(battle.terrain.region == -1, "... without the key the layer has no region")
		if battle.terrain.water_key != "":
			_check(battle.terrain.water_key != want, "... and falls back (%s)" % battle.terrain.water_key)


func _sim_hash_case() -> void:
	# the sim's hash does not see the key: the same scenario with and without it, 20 ticks
	var r := _find("w_silty") if CData.pack == "west" else _find("r_north")
	var bs := _battles(CData.pack, r)
	var scn: Dictionary = CBattle.build(bs[0], bs[1], 0)["scenario"]
	var s2 := scn.duplicate(true)
	s2.erase("region")
	var h: Array = []
	for sc in [scn, s2]:
		var sim := BattleSim.new()
		sim.setup(sc, 11)
		for i in 20:
			sim.step()
		h.append(sim.state_hash())
	_check(h[0] == h[1], "the sim's state hash after 20 ticks is the same with and without the key (%s)" % str(h[0]))


func _run() -> void:
	var size := Vector2i(1280, 720)
	DisplayServer.window_set_size(size)
	root.size = size
	await _f(4)
	CData.use_pack("west")
	_sim_hash_case()
	await _case("west", "w_silty")
	await _case("west", "w_main")
	CData.use_pack("rome")
	_sim_hash_case()
	await _case("rome", "r_north")
	await _case("rome", "r_rocky")
	# a battle with no region keeps today's fallback
	await _open(Scenarios.make("skirmish"))
	_check(battle.terrain.region == -1, "a test scenario has no region")
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
