extends RefCounted
## Campaign save slots in user://campaigns/ (IndexedDB in the browser).
## One file per campaign, rewritten on every autosave (each submitted turn,
## each resolved battle, each order change): {"meta", "state", "session"}.
## "state" is the campaign state (campaign/cstate.gd); "session" is the
## hot-seat bookkeeping that is not part of the shared state: submissions
## already made this turn, the orders being planned, and when each player
## last saw the map (for the turn summary). Export / import turn the whole
## file into one line of text (gzip + base64) to pass between devices.

const CState := preload("res://campaign/cstate.gd")
const CData := preload("res://campaign/cdata.gd")

const DIR := "user://campaigns/"
const EXPORT_PREFIX := "SCC1:"
const TESTS_SUBDIR := "tests/"
## A save is written as slot.json.tmp, then renamed over slot.json with the previous one kept as slot.json.bak.
## Reading tries a complete slot.json.tmp (newest: the write got that far), then slot.json, then slot.json.bak.
const SUFFIXES := [".tmp", "", ".bak"]
const FAIL_TEXT := "Could not save: the browser's storage is full or blocked."
## Largest unpacked size an import accepts (the size in the pasted text is not trusted).
const MAX_IMPORT_BYTES := 64 * 1024 * 1024
## True when the latest save failed (the screens that open a campaign show FAIL_TEXT).
static var failed := false
## A plain sentence for the next campaign screen to show once (a save was kept apart from another), then cleared.
static var notice := ""
static var _list_sig := ""
static var _list_cache: Array = []

## Sub-folder of DIR that saves go to ("" = the player's own list, which the
## Continue screen reads; Saves.list() never looks into sub-folders). Set to
## "tests/" automatically for runs of tests/*.gd and tools/*.gd and for the
## testing aids (--details, --popup=, --host-start=, --scenario=, --campaign=,
## --story=); a caller may also set it. Reads fall back to the top folder, so
## a test aid can open a real save without touching it.
static var subdir := ""
static var _auto_done := false


static func _test_run() -> bool:
	var args := OS.get_cmdline_args()
	for i in args.size():
		var a := str(args[i])
		if (a == "-s" or a == "--script") and i + 1 < args.size():
			var sp := str(args[i + 1]).replace("\\", "/")
			if sp.contains("tests/") or sp.contains("tools/"):
				return true
	for a in OS.get_cmdline_user_args():
		var u := str(a)
		if u == "--details" or u.begins_with("--popup=") or u.begins_with("--host-start=") \
				or u.begins_with("--scenario=") or u.begins_with("--campaign=") or u.begins_with("--story="):
			return true
	return false


## Folder saves are written to.
static func dir() -> String:
	if not _auto_done:
		_auto_done = true
		if subdir == "" and _test_run():
			subdir = TESTS_SUBDIR
	return DIR + subdir


## Folder holding a slot's files: the current folder's when it has any of them, else the top folder's.
static func _base(slot: String) -> String:
	var d := dir()
	if subdir != "":
		for suf in SUFFIXES:
			if FileAccess.file_exists(d + slot + ".json" + suf):
				return d
		for suf in SUFFIXES:
			if FileAccess.file_exists(DIR + slot + ".json" + suf):
				return DIR
	return d


static func slot_for(name: String, p_seed: int) -> String:
	var clean := ""
	for ch in name.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			clean += ch
	if clean == "":
		clean = "campaign"
	return "%s_%d" % [clean.substr(0, 24), p_seed]


static func save(slot: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(dir())
	var st: Dictionary = data["state"]
	var keep := CData.pack
	CData.use_state(st)  # names and dates are the state's pack's (formatted now, stored in the meta)
	var factions: Array = []
	for h in st["humans"]:
		factions.append(CData.faction_name(int(h)))
	data["meta"] = {"slot": slot, "name": str(st["name"]), "turn": int(st["turn"]),
		"date": CData.date_text(int(st["turn"])), "factions": factions,
		"pack": str(st.get("pack", "rome")),
		"saved_at": int(Time.get_unix_time_from_system()), "phase": str(st["phase"])}
	CData.use_pack(keep)
	failed = not _write(dir() + slot + ".json", JSON.stringify(data, "", true))
	_list_sig = ""
	return not failed


## Temporary file first, then the previous save to .bak and the temporary file over the save.
## Whatever step is cut short, one of slot.json, a complete slot.json.tmp or slot.json.bak holds a whole save.
static func _write(path: String, text: String) -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	var err := f.get_error()
	f.close()
	if err != OK or FileAccess.get_file_as_string(tmp).length() != text.length():
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(path):
		if not _parses(path):   # (a damaged save must not replace a good .bak)
			DirAccess.remove_absolute(path)
		else:
			DirAccess.copy_absolute(path, path + ".bak")
	if _cut_at == 1:
		return false
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if _cut_at == 2:
		return false
	return DirAccess.rename_absolute(tmp, path) == OK


## Test hook: stop a write after the temporary file (1) or after the old save is gone (2), as a closed tab would.
static var _cut_at := 0


static func _parses(path: String) -> bool:
	return not parse(FileAccess.get_file_as_string(path)).is_empty()


static func load_slot(slot: String) -> Dictionary:
	var base := _base(slot)
	for suf in SUFFIXES:
		var p: String = base + slot + ".json" + suf
		if not FileAccess.file_exists(p):
			continue
		var data := parse(FileAccess.get_file_as_string(p))
		if not data.is_empty():
			return data
	return {}


static func parse(text: String) -> Dictionary:
	var v = _json(text)
	if _why(v) != "":
		return {}
	var data: Dictionary = CState.normalise(v)
	var st: Dictionary = data["state"]
	var keep := CData.pack   # (migrate makes the save's pack the active one; listing saves must not leave the title on another setting)
	CState.migrate(st)  # (makes the save's pack the active one; saves of formats below MIN_VERSION never get here: _why refuses them)
	CData.use_pack(keep)
	if not data.has("session"):
		data["session"] = {}
	return data


## Why save text cannot be opened, in words for the player ("" when it can).
static func problem(text: String) -> String:
	return _why(_json(text))


## Parsed JSON, or null (a JSON object's parse() reports a bad text quietly, parse_string() logs an engine error).
static func _json(text: String):
	var j := JSON.new()
	return j.data if j.parse(text) == OK else null


static func _why(v) -> String:
	if not (v is Dictionary) or not ((v as Dictionary).get("state", null) is Dictionary):
		return "damaged: the file is cut short or not a campaign"
	var st: Dictionary = v["state"]
	if str(st.get("format", "")) != CState.FORMAT:
		return "not a campaign save of this game"
	if int(st.get("version", 0)) > CState.VERSION:
		return "made by a newer version of the game: reload the page to update"
	if int(st.get("version", 0)) < CState.MIN_VERSION:
		return "made by an older version of the game and cannot be continued"
	if not CData.has_pack(str(st.get("pack", "rome"))):
		return "made for a setting this version of the game does not have (%s)" % str(st.get("pack", "rome"))
	return ""


## True when a slot has a file (a save, a temporary file or a backup) in its folder.
static func slot_exists(slot: String) -> bool:
	var base := _base(slot)
	for suf in SUFFIXES:
		if FileAccess.file_exists(base + slot + ".json" + suf):
			return true
	return false


## A slot no saved campaign uses: `slot` itself, else slot_2, slot_3 ... (a new campaign or an import with the same name and
## seed must not replace a saved one). Sets `notice` when it had to change the name.
static func free_slot(slot: String) -> String:
	if not slot_exists(slot):
		return slot
	var k := 2
	while slot_exists("%s_%d" % [slot, k]):
		k += 1
	var out := "%s_%d" % [slot, k]
	notice = "A saved campaign already had this name and seed, so this one is saved beside it as \"%s\"." % out
	return out


## Saved campaigns, newest first: [{slot, name, turn, date, factions, saved_at, story (1 for a story campaign)}].
## The result is kept until a file of the folder changes (a name or a modified time), so the menu does not parse every save on each visit.
static func list() -> Array:
	var d := DirAccess.open(dir())
	if d == null:
		return []
	var slots: Array = []
	var sig := dir()
	for fn in d.get_files():
		var sl := ""
		for suf in SUFFIXES:
			if fn.ends_with(".json" + suf):
				sl = fn.trim_suffix(".json" + suf)
		if sl == "":
			continue
		sig += "|" + fn + ":" + str(FileAccess.get_modified_time(dir() + fn))
		if not slots.has(sl):
			slots.append(sl)
	if sig == _list_sig:
		return _list_cache.duplicate(true)
	var out: Array = []
	for sl in slots:
		var data := load_slot(sl)
		if data.is_empty():
			out.append(_unreadable(sl))
			continue
		if not data.has("meta"):
			continue
		var m: Dictionary = data["meta"]
		m["slot"] = sl
		var stt = data.get("state", {})
		m["story"] = 1 if (stt is Dictionary and stt.get("story", null) != null) else 0   # (the Story Campaign page lists these; the Grand Campaign page the rest)
		out.append(m)
	out.sort_custom(func(a, b): return int(a.get("saved_at", 0)) > int(b.get("saved_at", 0)))
	_list_sig = sig
	_list_cache = out.duplicate(true)
	return out


## The row of a save that cannot be opened (and has no readable backup): {slot, name, unreadable: the reason, saved_at, ...}.
static func _unreadable(slot: String) -> Dictionary:
	var base := _base(slot)
	var why := "damaged: the file is cut short or not a campaign"
	var at := 0
	for suf in SUFFIXES:
		var p: String = base + slot + ".json" + suf
		if FileAccess.file_exists(p):
			why = problem(FileAccess.get_file_as_string(p))
			at = FileAccess.get_modified_time(p)
			break
	return {"slot": slot, "name": slot, "unreadable": why, "saved_at": at, "turn": 0, "date": "", "factions": [],
		"pack": "rome", "story": 0}


static func delete(slot: String) -> void:
	for suf in SUFFIXES:
		DirAccess.remove_absolute(dir() + slot + ".json" + suf)
	_list_sig = ""


static func export_text(data: Dictionary) -> String:
	var raw := JSON.stringify(data, "", true).to_utf8_buffer()
	var packed := raw.compress(FileAccess.COMPRESSION_GZIP)
	return EXPORT_PREFIX + str(raw.size()) + ":" + Marshalls.raw_to_base64(packed)


## Exported text -> save data ({} if it cannot be read).
static func import_text(text: String) -> Dictionary:
	var t := text.strip_edges().replace("\n", "").replace(" ", "")
	if not t.begins_with(EXPORT_PREFIX):
		return parse(text)  # plain JSON also works
	t = t.substr(EXPORT_PREFIX.length())
	var colon := t.find(":")
	if colon < 0:
		return {}
	var n := int(t.substr(0, colon))
	if n <= 0 or n > MAX_IMPORT_BYTES:
		return {}
	var packed := Marshalls.base64_to_raw(t.substr(colon + 1))
	if packed.is_empty():
		return {}
	var raw := packed.decompress(n, FileAccess.COMPRESSION_GZIP)
	if raw.size() != n:
		return {}
	return parse(raw.get_string_from_utf8())
