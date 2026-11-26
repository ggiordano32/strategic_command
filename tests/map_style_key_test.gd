extends SceneTree
## Rome opens in the table style and has its own Key rows (view only, 2026-11-26): "auto" is the table style for both
## packs and "relief" stays a choice; the Rome Key shows galleys, no flota, hurricane or wreck row and keeps the ferry
## row; the West Key keeps its sailing ship, flota and docked-at-the-quay rows; the Rome chart zones are baked (the
## sidecar key matches). Headless:  godot --headless --path . -s tests/map_style_key_test.gd
const CData := preload("res://campaign/cdata.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const MapKey := preload("res://game/campaign/map_key.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const GeoFields := preload("res://game/campaign/geo_fields.gd")

var _ok := true


func _check(c: bool, what: String) -> void:
	if not c:
		print("FAIL " + what)
		_ok = false


func _labels(pack: String) -> PackedStringArray:
	PackView.use_pack(pack)
	var k := MapKey.new()
	k.set_format(6, CData.faction_color(0), CData.faction_color(1))
	var out := PackedStringArray()
	for r in k.rows():
		out.append(str(r[0]))
	var n := k.row_count()
	_check(n >= 25, "%s: the key has its rows (%d)" % [pack, n])
	k.free()
	return out


func _has(labels: PackedStringArray, begin: String) -> bool:
	for l in labels:
		if l.begins_with(begin):
			return true
	return false


func _initialize() -> void:
	MapView._pref_loaded = true   # (the player's settings.cfg stays out of it)
	MapView.style_pref = "auto"
	for pack in ["rome", "west"]:
		PackView.use_pack(pack)
		_check(MapView.table_on(), "%s: auto is the table style" % pack)
		MapView.style_pref = "relief"
		_check(not MapView.table_on(), "%s: relief stays a choice" % pack)
		MapView.style_pref = "table"
		_check(MapView.table_on(), "%s: table is a choice" % pack)
		MapView.style_pref = "auto"
	var rome := _labels("rome")
	_check(_has(rome, "Fleet: oared galleys") and not _has(rome, "Fleet: ships in"), "rome: the fleet row is galleys")
	_check(_has(rome, "Docked fleet: in the harbour") and not _has(rome, "Docked fleet: at the quay"), "rome: the docked row has oars shipped")
	_check(not _has(rome, "The flota") and not _has(rome, "Hurricane") and not _has(rome, "Wreck"), "rome: no flota, hurricane or wreck row")
	_check(_has(rome, "Ferry crossing") and _has(rome, "Port:") and _has(rome, "Blockaded port") and _has(rome, "Sea lane:"), "rome: ferry, port, blockade and lane rows")
	var west := _labels("west")
	_check(_has(west, "Fleet: ships in") and _has(west, "The flota") and _has(west, "Docked fleet: at the quay") and _has(west, "Hurricane") and _has(west, "Wreck"), "west: its sailing ship, flota, storm and wreck rows")
	_check(not _has(west, "Ferry crossing") and not _has(west, "Fleet: oared"), "west: no ferry row, no galleys")
	# the baked chart fields of Rome match the data (a stale key would fall back to the runtime build)
	PackView.use_pack("rome")
	_check(MapView._chart_baked("z") != null and MapView._chart_baked("d") != null, "rome: the baked chart fields load (key matches CHART and the coast)")
	PackView.use_pack("west")
	_check(MapView._chart_baked("z") != null and MapView._chart_baked("d") != null, "west: the baked chart fields load")
	print("%s map style and key (rome opens in the table style; galleys; chart baked)" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
