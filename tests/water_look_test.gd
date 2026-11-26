extends SceneTree
## The water of its place (game/water_look.gd), headless:
##   godot --headless --script res://tests/water_look_test.gd
## Every palette row is complete and in range, the chooser tells the places apart as the design says (Caribbean islands, Gulf and
## Main, mangrove coasts, West rivers and the lake, Mediterranean, Rome's Atlantic and rocky shores, rivers, snow), the sea
## shader's six stops run from the bed through the clear tone to the deep one, the weather's sky darkens with the storm, and the sea
## and ground shaders declare the uniforms the table sets.

const WaterLook := preload("res://game/water_look.gd")
const Weather := preload("res://game/weather.gd")

var _ok := true


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _lum(v: Vector3) -> float:
	return v.dot(Vector3(0.3, 0.59, 0.11))


func _initialize() -> void:
	for k in WaterLook.PAL:
		var p: Dictionary = WaterLook.PAL[k]
		var good := true
		for c in ["bed", "clear", "mid", "deep"]:
			var v: Vector3 = p[c]
			good = good and v.x >= 0.0 and v.y >= 0.0 and v.z >= 0.0 and v.x <= 1.0 and v.y <= 1.0 and v.z <= 1.0
		good = good and _lum(p["deep"]) < _lum(p["mid"]) and _lum(p["mid"]) < _lum(p["clear"])
		good = good and float(p["clar"]) > 0.0 and float(p["foam"]) > 0.0 and float(p["rough"]) > 0.0 and float(p["refl"]) > 0.0
		_check(good, "palette %s: colours in range, getting darker with depth, amounts positive" % k)
	var W := WaterLook
	_check(W.choose("west", 3, W.SEA, "havana", "Cuba") == "w_island", "Havana: island water")
	_check(W.choose("west", 2, W.SEA, "veracruz", "Mexico") == "w_main", "Veracruz: the Main's greener water")
	_check(W.choose("west", 2, W.SEA, "portobelo", "Central America") == "w_main", "Portobelo: the Main")
	_check(W.choose("west", 3, W.SEA, "bluefields", "Central America") == "w_silty", "Bluefields: mangrove silt")
	_check(W.choose("west", 3, W.RIVER) == "w_river", "a West river: tea-brown")
	_check(W.choose("west", 3, W.LAKE) == "w_lake", "Tayasal: jade lake")
	_check(W.choose("west", 2, W.SEA) == "w_main", "a land battle on dry West ground (no region): the Main")
	_check(W.choose("west", 3, W.SEA) == "w_island", "a land battle on green West ground (no region): the islands")
	_check(W.choose("rome", 2, W.SEA, "sicilia_or", "Islands") == "r_med", "Syracuse: Mediterranean")
	_check(W.choose("rome", 3, W.SEA, "lusitania", "Iberia") == "r_north", "Lusitania: Atlantic grey-green")
	_check(W.choose("rome", 3, W.SEA) == "r_north", "a Rome land battle on green ground: the cold coast")
	_check(W.choose("rome", 4, W.SEA) == "r_rocky", "a Rome land battle on rocky ground: dark rocky water")
	_check(W.choose("rome", 2, W.RIVER) == "r_river", "a Rome river: green-brown")
	_check(W.choose("rome", 2, W.SEA, "", "", true) == "steel", "snow cover: steel grey-green on either pack")
	_check(W.choose("nowhere", 0, W.SEA) == "r_med" and W.get_pal("zzz") == W.PAL["r_med"], "an unknown place falls back to the Mediterranean")
	# second pass (2026-11-26): a river is a dark, cool channel, not a dirt road; the Mediterranean and the island sea are less bright
	for k in ["w_river", "r_river"]:
		var rp: Dictionary = W.PAL[k]
		var rm: Vector3 = rp["mid"]
		var rc: Vector3 = rp["clear"]
		_check(rm.y > rm.x and _lum(rm) < 0.3 and _lum(rp["deep"]) < 0.2 and float(rp["refl"]) >= 0.9, "%s: the channel is cool (green over red), dark, and throws the sky back" % k)
		_check(rc.y >= rc.x and rc.y > rc.z, "%s: even the margin's clear tone is greener than a dirt road's" % k)
	_check(_lum(W.PAL["w_island"]["clear"]) < 0.62 and _lum(W.PAL["r_med"]["clear"]) < _lum(W.PAL["w_island"]["clear"]) and _lum(W.PAL["r_rocky"]["clear"]) < _lum(W.PAL["r_med"]["clear"]),
		"the clear tones: island sea toned down, the Mediterranean below it, the rocky coasts darker still")
	_check(float(W.PAL["r_med"]["clar"]) < float(W.PAL["w_island"]["clar"]), "the Mediterranean's pale band is narrower than the islands'")
	var st := W.sea_stops(W.PAL["w_island"])
	var ok := true
	var prev := 2.0
	for k in ["c_shal", "c_tq", "c_mid", "c_blue", "c_deep"]:
		var l := _lum(st[k])
		ok = ok and l <= prev + 0.0001
		prev = l
	_check(ok and st["c_sand"] == W.PAL["w_island"]["bed"], "the sea's stops fall from the clear tone to the deep one, the bed first")
	var clear := W.sky_of(Weather.spec("clear"))
	var over := W.sky_of(Weather.spec("overcast"))
	var storm := W.sky_of(Weather.spec("storm"))
	_check(clear.w == 0.0 and over.w > 0.3 and storm.w == 1.0, "the sky's overcast share: clear 0, overcast between, storm 1")
	_check(_lum(Vector3(storm.x, storm.y, storm.z)) < _lum(Vector3(over.x, over.y, over.z)) and _lum(Vector3(over.x, over.y, over.z)) < _lum(Vector3(clear.x, clear.y, clear.z)),
		"the sky darkens clear, overcast, storm")
	for f in ["res://game/sea_water_body.gdshaderinc", "res://game/terrain_body.gdshaderinc"]:
		var src := FileAccess.get_file_as_string(f)
		_check(src.contains("uniform vec4 wl_par") and src.contains("uniform vec3 wl_sky") and src.contains("uniform float wl_ovc"), "%s declares the place's uniforms" % f.get_file())
	_check(FileAccess.get_file_as_string("res://game/terrain_body.gdshaderinc").contains("uniform vec3 wl_bed"), "the ground shader has the bed and the three tones")
	var tb := FileAccess.get_file_as_string("res://game/terrain_body.gdshaderinc")
	_check(tb.contains("rivprof") and tb.contains("sv.a * 240.0") and tb.contains("rif"), "the ground shader has the river's depth profile, the 240 m shore ramp and the ford's riffles")
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)
