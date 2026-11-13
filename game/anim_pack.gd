extends Node
## The animation set's sheet pages for the web (docs/design/art_pipeline.md "The animation pilot"): assets/sprites_anim is left out of
## index.pck (tools/export_web.sh writes it as build/web/anim.pck), so a phone on Low or the compatible path never downloads it. A
## battle at High on the GPU path (or with ?anim-pilot=1) fetches anim.pck from the page's own origin in the background (an
## HTTPRequest, written to user://, mounted with ProjectSettings.load_resource_pack) and View3D upgrades the men to the animation
## frames when it lands; until then, and on a failure, the battle draws the base frames. Native builds have the files in the main
## pack and never fetch. View only.

const PACK_NAME := "anim.pck"
const LOCAL := "user://anim.pck"
const PROBE := "res://assets/sprites_anim/manifest.json"

static var inst: Node = null
static var failed := false

var url := ""
var _req: HTTPRequest = null
var _done := Callable()


static func present() -> bool:
	return FileAccess.file_exists(PROBE)


## True when a fetch makes sense: the web, the pages not mounted, no earlier failure.
static func wanted() -> bool:
	return OS.has_feature("web") and not present() and not failed


## The page's directory plus the pack, versioned by the stamp's "ob:" token (the sheets' content hash).
static func pack_url(base: String, stamp: String) -> String:
	var b := base.get_slice("#", 0).get_slice("?", 0)
	b = b.substr(0, b.rfind("/") + 1)
	var v := ""
	for part in stamp.split(" ", false):
		if part.begins_with("ob:"):
			v = part.substr(3)
	return b + PACK_NAME + (("?v=" + v) if v != "" else "")


## Starts the fetch (once); `done` is called with true when the pages are mounted.
static func fetch(done: Callable) -> void:
	if inst != null and is_instance_valid(inst):
		inst._done = done
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	inst = (load("res://game/anim_pack.gd") as GDScript).new()
	inst.name = "AnimPack"
	inst._done = done
	tree.root.add_child(inst)
	inst.start()


func start() -> void:
	var base := "http://localhost/"
	if OS.has_feature("web"):
		var bb = JavaScriptBridge.eval("document.baseURI", true)
		if bb is String:
			base = bb
	var stamp := ""
	if FileAccess.file_exists("res://build_stamp.txt"):
		stamp = FileAccess.get_file_as_string("res://build_stamp.txt").strip_edges()
	url = pack_url(base, stamp)
	_req = HTTPRequest.new()
	add_child(_req)
	_req.request_completed.connect(_on_done)
	if _req.request(url) != OK:
		_finish(false)


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.is_empty():
		push_warning("anim pack: %s answered %d (result %d)" % [url, code, result])
		_finish(false)
		return
	var f := FileAccess.open(LOCAL, FileAccess.WRITE)
	if f == null:
		_finish(false)
		return
	f.store_buffer(body)
	f.close()
	_finish(ProjectSettings.load_resource_pack(LOCAL) and present())


func _finish(ok: bool) -> void:
	if not ok:
		failed = true
	if _done.is_valid():
		_done.call(ok)
	queue_free()
	inst = null
