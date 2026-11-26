extends SceneTree
## The server's refusal of an upload computed by other rules (409 "stale_build"),
## against a fake API:  godot --headless --path . -s tests/online_refusal_test.gd
## The client shows the reload prompt (stale flag, screen told), keeps the
## fought battle's result in the outbox (the outcome only: the state computed
## by the old build is dropped and the new build applies the outcome after the
## reload), stores nothing, and goes on normally once the page is reloaded
## (a fresh client against a server that now accepts).

const OnlineCampaign := preload("res://game/net/online_campaign.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")

const DIR := "user://online_refusal_test/"
var fails := 0


class FakeApi extends Node:
	var st: Dictionary = {}
	var version := 1
	var st_hash := ""
	var posts: Array = []
	var refuse := true
	var battles: Array = []

	func call_api(method: String, path: String, body = null, _token: String = "", _opts: Dictionary = {}) -> Dictionary:
		var p := path.get_slice("?", 0)
		if method == "GET" and p == "/api/c/cid":
			return _ok({"version": version, "format_version": CState.VERSION, "phase": str(st["phase"]), "all_in": true, "seq": version,
				"submitted": [], "battles": battles, "missing": [], "seats": []})
		if method == "GET" and p == "/api/c/cid/state":
			return _ok({"state": st, "hash": st_hash, "version": version, "kind": "turn"})
		if method == "GET" and p == "/api/c/cid/resolve-input":
			return _ok({"base_version": version, "can_resolve": true, "all_in": true, "subs_rev": 1,
				"submissions": [CTurn.submission(st, 0, []), CTurn.submission(st, 1, [])]})
		if method == "POST" and p == "/api/c/cid/state":
			if refuse:
				return {"ok": false, "network": false, "status": 409, "error": "stale_build", "data": {"error": "stale_build"},
					"message": "A new version of the game is out."}
			posts.append(body)
			version += 1
			return _ok({"version": version})
		return _ok({})

	func _ok(d) -> Dictionary:
		return {"ok": true, "network": false, "status": 200, "error": "", "message": "", "data": d}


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
	oc.stale_check = func(): return false  # (the periodic probe says nothing is wrong: only the refusal tells)
	get_root().add_child(oc)
	oc.st = st
	oc.version = 1
	oc.state_hash = api.st_hash
	return oc


## A state in the battles phase: Rome's army of Samnium, staged one march from Apulia's town, storms it
## (the same set piece as campaign_test's battles; format 10, the only one).
func _battle_state() -> Dictionary:
	var st: Dictionary = CState.new_campaign("T", 11, [0, 1], {}, [], "rome")
	var rome := CData.faction_index("rome")
	var ap := CData.region_index("apulia")
	var a: Dictionary = CState.armies_of(st, rome)[1]
	var site := CGrid.site(ap)
	for c in CGrid.disc(site, 4):
		if CGrid.region(c) == ap and CGrid.cheb(c, site) == 4 and CGrid.passable(c):
			CState.place(a, c)
			break
	var subs: Array = []
	for h in st["humans"]:
		var orders: Array = []
		if int(h) == rome:
			orders.append({"t": "move", "army": int(a["id"]), "to": ap, "mode": CData.MODE_ASSAULT})
		subs.append(CTurn.submission(st, int(h), orders))
	st = CTurn.resolve_turn(st, subs)
	return st if not (st["battles"] as Array).is_empty() else {}


func _main() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var base: Dictionary = CState.new_campaign("T", 11, [0, 1], {}, [], "rome")
	await _turn(base)
	await _battle()
	print("online_refusal_test: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	quit(1 if fails > 0 else 0)


func _turn(st: Dictionary) -> void:
	var api := FakeApi.new()
	get_root().add_child(api)
	var oc := _client(api, st)
	var seen := []
	oc.changed.connect(func(w): seen.append(w))
	_eq("refused turn", await oc.resolve_now(false), "stale_build")
	_eq("prompt: stale flag", oc.stale, true)
	_eq("prompt: screen told", seen.has("summary"), true)
	_eq("nothing adopted", oc.version, 1)
	_eq("the refusal is remembered (a probe cannot clear it)", await oc.build_ok(), false)
	var r: Dictionary = await oc.answer_story(1, 0)
	_eq("story refused too", str(r.get("error", "")), "stale_build")
	# Reload: a fresh client, a server that accepts.
	api.refuse = false
	var oc2 := _client(api, st)
	_eq("after reload resolves", await oc2.resolve_now(false), "ok")
	_eq("after reload: uploaded", api.posts.size(), 1)
	oc.queue_free()
	oc2.queue_free()
	api.queue_free()


func _battle() -> void:
	var st := _battle_state()
	if st.is_empty():
		fails += 1
		printerr("FAIL no battle state found")
		return
	var b: Dictionary = st["battles"][0]
	var bid := int(b["id"])
	var out := CBattle.formula(st, b)
	var api := FakeApi.new()
	get_root().add_child(api)
	api.battles = [{"id": bid}]
	var oc := _client(api, st)
	_eq("refused battle", await oc.upload_battle(bid, out), "stale_build")
	_eq("prompt: stale flag", oc.stale, true)
	_eq("outbox keeps the result", oc.outbox.size(), 1)
	_eq("outbox item: the outcome", (oc.outbox[0]["outcome"] as Dictionary).is_empty(), false)
	_eq("outbox item: no state computed by the old build", oc.outbox[0].has("gz"), false)
	_eq("nothing adopted", oc.version, 1)
	# The outbox is on disk: a reload reads it back and the new build applies it.
	api.refuse = false
	var oc2 := _client(api, st)
	oc2._load_cache()
	_eq("outbox survives the reload", oc2.outbox.size(), 1)
	_eq("sent after the reload", await oc2._flush_outbox(), "ok")
	_eq("outbox empty", oc2.outbox.size(), 0)
	_eq("uploaded once", api.posts.size(), 1)
	if api.posts.size() == 1:
		var want := CState.hash_text(CState.normalise(JSON.parse_string(CState.to_json(CTurn.apply_battle(st, bid, out)))))
		_eq("the new build's state, from the outcome", str(api.posts[0]["hash"]), want)
	oc.queue_free()
	oc2.queue_free()
	api.queue_free()
