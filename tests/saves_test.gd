extends SceneTree
## Campaign saves (docs/design: the 2026-11-26 view audit V4, V5, V10 and campaign audit C4 to C6): the write goes through a
## temporary file and keeps a .bak; a write cut at either step loses nothing; a save that cannot be read is listed with its
## reason (damaged, newer version, unknown setting) instead of vanishing; a new campaign never replaces a saved one with the
## same name and seed; the import caps the size it unpacks; the list is kept until a file changes.
##   godot --headless --path . -s tests/saves_test.gd
const Saves := preload("res://game/campaign/saves.gd")
const CState := preload("res://campaign/cstate.gd")
const CData := preload("res://campaign/cdata.gd")
var fails := 0


func _ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
		print("FAIL ", what)


func _data(turn: int) -> Dictionary:
	var st := CState.new_campaign("Savetest", 5, [0], {}, [], CData.pack)
	st["turn"] = turn
	return {"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}


func _put(slot: String, suf: String, text: String) -> void:
	var f := FileAccess.open(Saves.dir() + slot + ".json" + suf, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _row(slot: String) -> Dictionary:
	for m in Saves.list():
		if str(m["slot"]) == slot:
			return m
	return {}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(Saves.dir())
	var sl := "savestest_a"
	for x in ["savestest_a", "savestest_b", "savestest_c", "savestest_d", "savestest_e", "savestest_a_2", "savestest_f", "savestest_g"]:
		Saves.delete(x)
	# write, rewrite: the previous one is kept
	_ok(Saves.save(sl, _data(3)), "first save")
	_ok(int(Saves.load_slot(sl)["state"]["turn"]) == 3, "reads back")
	_ok(Saves.save(sl, _data(4)), "second save")
	_ok(FileAccess.file_exists(Saves.dir() + sl + ".json.bak"), "a .bak is kept")
	_ok(not FileAccess.file_exists(Saves.dir() + sl + ".json.tmp"), "no temporary file is left")
	_ok(int(Saves.load_slot(sl)["state"]["turn"]) == 4, "the newest is read")
	# list is cached and follows a write
	_ok(int(_row(sl).get("turn", -1)) == 4, "list shows turn 4")
	Saves.save(sl, _data(5))
	_ok(int(_row(sl).get("turn", -1)) == 5, "list follows a write")
	var n := Saves.list().size()
	_ok(Saves.list().size() == n and not Saves.list().is_empty(), "list is stable")
	# a write cut after the temporary file, and after the old save was removed: nothing is lost
	Saves._cut_at = 1
	_ok(not Saves.save(sl, _data(6)), "a cut write reports failure")
	_ok(int(Saves.load_slot(sl)["state"]["turn"]) == 6, "cut after tmp: the complete tmp is read")
	Saves._cut_at = 2
	Saves.save(sl, _data(7))
	_ok(not FileAccess.file_exists(Saves.dir() + sl + ".json"), "cut 2: the save file is gone")
	_ok(int(Saves.load_slot(sl)["state"]["turn"]) == 7, "cut after removal: tmp is read")
	Saves._cut_at = 0
	# a truncated tmp and no main: the .bak answers; a truncated main: the .bak answers
	_put(sl, ".tmp", "{\"meta\": {\"slot")
	DirAccess.remove_absolute(Saves.dir() + sl + ".json")
	var got := Saves.load_slot(sl)
	_ok(not got.is_empty(), "truncated tmp: the backup is read")
	_put(sl, "", "{\"state\": {\"na")
	DirAccess.remove_absolute(Saves.dir() + sl + ".json.tmp")
	_ok(not Saves.load_slot(sl).is_empty(), "truncated save: the backup is read")
	_ok(Saves.save(sl, _data(8)), "save over a damaged file")
	_ok(int(Saves.load_slot(sl)["state"]["turn"]) == 8, "saved over damage")
	# unreadable saves are listed with a reason
	_put("savestest_b", "", "{\"state\": {\"na")
	_ok(str(_row("savestest_b").get("unreadable", "")).begins_with("damaged"), "damaged is listed: %s" % _row("savestest_b"))
	var nv := _data(1)
	nv["state"]["version"] = CState.VERSION + 5
	_put("savestest_c", "", JSON.stringify(nv))
	_ok(str(_row("savestest_c").get("unreadable", "")).contains("newer version"), "newer version is listed")
	var ov := _data(1)
	ov["state"]["version"] = 9
	_put("savestest_f", "", JSON.stringify(ov))
	_ok(str(_row("savestest_f").get("unreadable", "")).contains("made by an older version of the game and cannot be continued"), "a format 9 save is listed as older: %s" % _row("savestest_f"))
	_ok(Saves.load_slot("savestest_f").is_empty(), "a format 9 save is not loaded")
	_ok(Saves.problem(JSON.stringify(ov)).contains("older version"), "Saves.problem refuses a format 9 save")
	var o10 := _data(1)
	o10["state"]["version"] = 10   # (format 10: the 20 px grid, 2026-11-26)
	_put("savestest_g", "", JSON.stringify(o10))
	_ok(str(_row("savestest_g").get("unreadable", "")).contains("made by an older version of the game and cannot be continued"), "a format 10 save is listed as older: %s" % _row("savestest_g"))
	_ok(Saves.load_slot("savestest_g").is_empty() and Saves.problem(JSON.stringify(o10)).contains("older version"), "a format 10 save is not loaded")
	var np := _data(1)
	np["state"]["pack"] = "nopack"
	_put("savestest_d", "", JSON.stringify(np))
	_ok(str(_row("savestest_d").get("unreadable", "")).contains("nopack"), "unknown pack is listed")
	_ok(Saves.load_slot("savestest_d").is_empty(), "unknown pack is not loaded")
	# a name and seed in use are not replaced
	var f1 := Saves.free_slot(sl)
	_ok(f1 == sl + "_2" and Saves.notice != "", "free_slot suffixes and says so: " + f1)
	Saves.notice = ""
	_ok(Saves.free_slot("savestest_e") == "savestest_e" and Saves.notice == "", "a free name is kept")
	# import: a pasted size is not trusted
	_ok(Saves.import_text("SCC1:99999999999:AAAA").is_empty(), "huge size refused")
	var back := Saves.import_text(Saves.export_text(_data(9)))
	_ok(not back.is_empty() and int(back["state"]["turn"]) == 9, "export / import round trip")
	for x in ["savestest_a", "savestest_b", "savestest_c", "savestest_d", "savestest_e", "savestest_a_2", "savestest_f", "savestest_g"]:
		Saves.delete(x)
	print("RESULT: ", "PASS" if fails == 0 else "FAIL %d" % fails)
	quit(1 if fails > 0 else 0)
