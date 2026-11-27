extends SceneTree
## The online client's guards (audit C3, C4, C9, C10), against a fake API:
##   godot --headless --path . -s tests/online_stale_test.gd
## C3: told the server runs another build, the client neither resolves a turn,
##     uploads a battle result nor answers a story choice (the result stays
##     in the outbox, the screen is told); it goes on once the builds match.
## C4: a campaign whose content pack this build lacks is refused, by name.
## C9: the resolver adopts the parsed copy; a walk of resolved states fails on
##     any value that does not survive serialise, parse, normalise unchanged.
## C10: a failed auto-resolve is tried again (after a back-off), not dropped.

const OnlineCampaign := preload("res://game/net/online_campaign.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CData := preload("res://campaign/cdata.gd")
const CBattle := preload("res://campaign/cbattle.gd")

const DIR := "user://online_stale_test/"
var fails := 0


## The server, as far as the client uses it: one campaign, summary and state.
class FakeApi extends Node:
	var st: Dictionary = {}
	var version := 1
	var st_hash := ""
	var posts: Array = []
	var fail_resolve_input := false
	var all_in := true
	var fmt := CState.VERSION
	var posted_text := ""

	func call_api(method: String, path: String, body = null, _token: String = "", _opts: Dictionary = {}) -> Dictionary:
		var p := path.get_slice("?", 0)
		if method == "GET" and p == "/api/c/cid":
			return _ok({"version": version, "format_version": fmt, "phase": "plan", "all_in": all_in, "seq": version,
				"submitted": [], "battles": [], "missing": [], "seats": []})
		if method == "GET" and p == "/api/c/cid/state":
			var s: Dictionary = st if posted_text == "" else JSON.parse_string(posted_text)
			return _ok({"state": s, "hash": st_hash, "version": version, "kind": "turn"})
		if method == "GET" and p == "/api/c/cid/resolve-input":
			if fail_resolve_input:
				return {"ok": false, "network": true, "status": 0, "error": "network", "message": "", "data": {}}
			return _ok({"base_version": version, "can_resolve": true, "all_in": all_in, "subs_rev": 1,
				"submissions": [CTurn.submission(st, 0, []), CTurn.submission(st, 1, [])]})
		if method == "POST" and p == "/api/c/cid/state":
			posts.append(body)
			version += 1
			st_hash = str(body["hash"])
			posted_text = Marshalls.base64_to_raw(str(body["state_gz"])).decompress_dynamic(-1, 3).get_string_from_utf8()
			all_in = false
			return _ok({"version": version})
		return _ok({})

	func _ok(d) -> Dictionary:
		return {"ok": true, "network": false, "status": 200, "error": "", "message": "", "data": d}


var stale_flag := false


func _initialize() -> void:
	_main.call_deferred()


func _eq(what: String, got, want) -> void:
	if got != want:
		fails += 1
		printerr("FAIL %s: got %s, want %s" % [what, str(got), str(want)])


func _client(api: FakeApi, st: Dictionary) -> OnlineCampaign:
	api.st = st
	api.st_hash = CState.hash_text(st)
	api.version = 1
	var oc: OnlineCampaign = OnlineCampaign.new()
	oc.setup(api, "cid", 0, "tok", "rules1", "build1")
	oc.cache_dir = DIR
	oc.verify_enabled = false
	oc.resolve_grace = 0.0
	oc.stale_check = func(): return stale_flag
	get_root().add_child(oc)
	oc.st = st
	oc.version = 1
	oc.state_hash = api.st_hash
	return oc


func _main() -> void:
	var st: Dictionary = CState.new_campaign("T", 11, [0, 1], {}, [], "rome")
	await _stale(st)
	await _auto(st)
	await _pack(st)
	await _old_format(st, 9)
	await _old_format(st, 10)   # (format 10: the 20 px grid, 2026-11-26)
	_walk()
	print("online_stale_test: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	quit(1 if fails > 0 else 0)


func _stale(st: Dictionary) -> void:
	var api := FakeApi.new()
	get_root().add_child(api)
	var oc := _client(api, st)
	var seen := []
	oc.changed.connect(func(w): seen.append(w))
	# A turn: refused on a stale build, nothing uploaded, the screen told.
	stale_flag = true
	_eq("stale resolve", await oc.resolve_now(false), "stale_build")
	_eq("stale: no upload", api.posts.size(), 0)
	_eq("stale flag", oc.stale, true)
	_eq("screen told", seen.has("summary"), true)
	_eq("state kept", oc.version, 1)
	# A battle result: kept in the outbox, no upload, a retry set.
	_eq("stale battle", await oc.upload_battle(5, {"winner": 0}), "stale_build")
	_eq("outbox keeps it", oc.outbox.size(), 1)
	_eq("stale: still no upload", api.posts.size(), 0)
	_eq("flush retry set", oc._outbox_retry > 0.0, true)
	# A story answer: refused with the notice text.
	var r: Dictionary = await oc.answer_story(1, 0)
	_eq("stale story", str(r.get("error", "")), "stale_build")
	_eq("story text", str(r.get("message", "")), OnlineCampaign.STALE_TEXT)
	_eq("stale: story no upload", api.posts.size(), 0)
	# The builds match: the outbox goes on (this battle is not pending, so it
	# is dropped with a note) and a turn resolves and uploads.
	stale_flag = false
	await oc._flush_outbox()
	_eq("outbox flushed", oc.outbox.size(), 0)
	_eq("stale cleared", oc.stale, false)
	_eq("resolve after reload", await oc.resolve_now(false), "ok")
	_eq("uploaded once", api.posts.size(), 1)
	var body: Dictionary = api.posts[0]
	_eq("build sent", str(body["build"]), "build1")
	# C9: the resolver holds what the others will download.
	var parsed: Dictionary = CState.normalise(JSON.parse_string(api.posted_text))
	_eq("adopted the parsed copy", _first_diff(oc.st, parsed, "st"), "")
	_eq("hash is the parsed copy's", oc.state_hash, CState.hash_text(parsed))
	_eq("hash uploaded", str(body["hash"]), CState.hash_text(parsed))
	oc.queue_free()
	api.queue_free()


func _auto(st: Dictionary) -> void:
	var api := FakeApi.new()
	get_root().add_child(api)
	var oc := _client(api, st)
	stale_flag = false
	oc.summary = {"phase": "plan", "all_in": true}
	api.fail_resolve_input = true
	await oc._maybe_auto_resolve()
	_eq("failed: nothing uploaded", api.posts.size(), 0)
	_eq("failed: may be tried again", oc._auto_resolve_for, -1)
	_eq("failed: a back-off, not a loop", oc._auto_retry > 0.0, true)
	api.fail_resolve_input = false
	await oc._maybe_auto_resolve()
	_eq("retry resolves", api.posts.size(), 1)
	oc.queue_free()
	api.queue_free()


func _pack(st: Dictionary) -> void:
	_eq("known pack", OnlineCampaign.pack_refusal(st), "")
	_eq("pack named", OnlineCampaign.pack_refusal({"pack": "atlantis"}).contains("\"atlantis\""), true)
	var api := FakeApi.new()
	get_root().add_child(api)
	var other: Dictionary = st.duplicate(true)
	other["pack"] = "atlantis"
	var oc: OnlineCampaign = OnlineCampaign.new()
	oc.setup(api, "cid", 0, "tok", "rules1", "build1")
	oc.cache_dir = DIR
	get_root().add_child(oc)
	api.st = other
	api.st_hash = CState.hash_text(other)
	_eq("sync refused", await oc.sync(), false)
	_eq("refusal names the pack", oc.refused.contains("atlantis"), true)
	_eq("state not adopted", oc.st.is_empty(), true)
	oc.queue_free()
	api.queue_free()


## A campaign whose server summary says format 9 or 10 (the 20 px grid) is refused with the older-version sentence.
func _old_format(st: Dictionary, fmt: int) -> void:
	var api := FakeApi.new()
	api.fmt = fmt
	get_root().add_child(api)
	var oc: OnlineCampaign = OnlineCampaign.new()
	oc.setup(api, "cid", 0, "tok", "rules1", "build1")
	oc.cache_dir = DIR
	get_root().add_child(oc)
	api.st = st
	api.st_hash = CState.hash_text(st)
	_eq("old format %d: sync refused" % fmt, await oc.sync(), false)
	_eq("old format %d: the refusal" % fmt, oc.refused, "This campaign was made by an older version of the game and cannot be continued.")
	_eq("old format %d: state not adopted" % fmt, oc.st.is_empty(), true)
	oc.queue_free()
	api.queue_free()


## Resolved states of two packs, several turns each: every value survives
## serialise, parse, normalise unchanged (no float, bool or int key).
func _walk() -> void:
	for pack in ["rome", "west"]:
		CData.use_pack(pack)
		var fa := CData.faction_index("rome" if pack == "rome" else "new_spain")
		var fb := CData.faction_index("carthage" if pack == "rome" else "tierra_firme")
		var s: Dictionary = CState.new_campaign("W", 7, [fa, fb], {}, [], pack)
		var turns := 0
		while turns < 10 and str(s["phase"]) != "over":
			for b in (s["battles"] as Array).duplicate():
				s = CTurn.apply_battle(s, int(b["id"]), CBattle.formula(s, b))
				_eq("round trip battle " + pack, _first_diff(s, CState.normalise(JSON.parse_string(CState.to_json(s))), "battle"), "")
			s = CTurn.resolve_turn(s, [CTurn.submission(s, fa, []), CTurn.submission(s, fb, [])])
			var back: Dictionary = CState.normalise(JSON.parse_string(CState.to_json(s)))
			var d := _first_diff(s, back, "%s turn %d" % [pack, int(s["turn"])])
			_eq("round trip " + pack + " " + str(turns), d, "")
			_eq("hash " + pack + " " + str(turns), CState.hash_text(s), CState.hash_text(back))
			turns += 1
		_eq("walked a few turns " + pack, turns >= 3, true)
		if turns < 3:
			print("  walk stopped: phase %s battles %d turn %d" % [str(s["phase"]), (s["battles"] as Array).size(), int(s["turn"])])


## "" when a and b are the same in value and type everywhere, else where they differ.
func _first_diff(a, b, path: String) -> String:
	if typeof(a) != typeof(b):
		return "%s: type %d vs %d" % [path, typeof(a), typeof(b)]
	if a is Dictionary:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return "%s: size" % path
		for k in a:
			if typeof(k) != TYPE_STRING:
				return "%s: key %s is not a string" % [path, str(k)]
			if not (b as Dictionary).has(k):
				return "%s: key %s missing" % [path, k]
			var d := _first_diff(a[k], b[k], path + "." + str(k))
			if d != "":
				return d
		return ""
	if a is Array:
		if (a as Array).size() != (b as Array).size():
			return "%s: length" % path
		for i in (a as Array).size():
			var d2 := _first_diff(a[i], b[i], "%s[%d]" % [path, i])
			if d2 != "":
				return d2
		return ""
	if a != b:
		return "%s: %s vs %s" % [path, str(a), str(b)]
	return ""
