extends SceneTree
## The river bridge in the 3D battle view (game/bridge3d.gd; docs/design/art_pipeline.md "The river bridge"):
##   godot --headless --script res://tests/bridge3d_test.gd
## A bridge battle (custom setup river 1) builds the bridge; its deck's middle, direction, width and length match the sim's crossing
## (the sim's bridge cells all lie under the deck, the bank-to-bank span is the river's own width there) and the deck follows the
## ground; the West's is a timber trestle, Rome's has stone piers; under 1,500 triangles; Low builds a lighter one; the same seed
## builds the same bridge twice and another seed another; a ford builds none, nor a map without a river. Exits 0 / 1.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const CS := preload("res://game/custom/custom_setup.gd")
const CData := preload("res://campaign/cdata.gd")
const Bridge3D := preload("res://game/bridge3d.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UiScale := preload("res://game/ui_scale.gd")

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	UiScale.load_settings()
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _open(pack: String, seed_v: int, river: int) -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	CData.use_pack(pack)
	var st := CS.default_setup(seed_v)
	if river >= 0:
		st["map"]["river"] = river
	var bd := CS.build(st)
	battle = Battle.new()
	battle.custom_scenario = bd["scenario"]
	battle.seed_value = int(bd["seed"])
	battle.dive = false
	root.add_child(battle)
	await _f(5)


## The view's bridge made again at a level (0 High, 1 Low).
func _make(lv: int):
	var v = battle.view3d
	var b := Bridge3D.new()
	v.add_child(b)
	var made: bool = b.setup(v, lv)
	if not made:
		b.free()
		return null
	return b


func _checks(b, label: String) -> void:
	var sim = battle.sim
	var rl: Dictionary = sim.map_info["river"]
	var x0 := float(int(rl["x0"]))
	var x1 := float(int(rl["x1"]))
	_check(absf(b.mid.x - (x0 + x1) * 0.5) < 0.01 and absf(b.deck_w - (x1 - x0)) < 0.01 and absf(b.deck_w - MapGen.BRIDGE_W) < 0.01,
		"%s: the deck's middle and width are the crossing's (x %.0f .. %.0f, %.0f m wide)" % [label, x0, x1, b.deck_w])
	_check(b.dir == Vector2(0.0, 1.0), "%s: the deck runs along the crossing (north bank to south)" % label)
	# the river's own width at the crossing's middle: the water edges of MapGen
	var g: Dictionary = sim.riv
	var xm := int(b.mid.x)
	var top := float(MapGen.river_edge(g, xm, 1)) / 100.0
	var bot := float(MapGen.river_edge(g, xm, 0)) / 100.0
	_check(absf(b.span - (bot - top)) <= 3.0 and absf(b.mid.y - (top + bot) * 0.5) <= 1.5,
		"%s: bank to bank %.1f m about y %.1f (the river's %.1f m about %.1f)" % [label, b.span, b.mid.y, bot - top, (top + bot) * 0.5])
	_check(b.deck_len > b.span + 3.0, "%s: an abutment on each bank (deck %.1f m, span %.1f m)" % [label, b.deck_len, b.span])
	# every cell men cross on lies under the deck
	var rv: PackedByteArray = sim.rv
	var n := 0
	var out := 0
	for j in sim.ob_h:
		for i in sim.ob_w:
			if rv[j * sim.ob_w + i] == MapGen.R_BRIDGE:
				n += 1
				var p := Vector2(i * 2 + 1, j * 2 + 1)
				if absf(p.x - b.mid.x) > b.deck_w * 0.5 or absf(p.y - b.mid.y) > b.deck_len * 0.5:
					out += 1
	_check(n > 0 and out == 0, "%s: all %d crossing cells lie under the deck (%d outside)" % [label, n, out])
	# the mesh covers the deck's rectangle, and the deck follows the ground (men walk on it at the ground's height)
	var bb: AABB = b.body.mesh.get_aabb()
	_check(bb.position.x <= b.mid.x - b.deck_w * 0.5 + 0.01 and bb.end.x >= b.mid.x + b.deck_w * 0.5 - 0.01
		and bb.position.z <= b.mid.y - b.deck_len * 0.5 + 0.5 and bb.end.z >= b.mid.y + b.deck_len * 0.5 - 0.5, "%s: the mesh covers the deck (%s)" % [label, str(bb)])
	var worst_lo := 9.0
	var worst_hi := -9.0
	for k in 21:
		var z: float = b.mid.y - b.deck_len * 0.5 + b.deck_len * float(k) / 20.0
		for x in [b.mid.x - b.deck_w * 0.5, b.mid.x, b.mid.x + b.deck_w * 0.5]:
			var dy: float = b._topx(x, z) - b._gh(x, z)
			worst_lo = minf(worst_lo, dy)
			worst_hi = maxf(worst_hi, dy)
	_check(worst_lo >= 0.04 and worst_hi <= 0.45, "%s: the plank tops stand %.2f .. %.2f m above the ground along the deck" % [label, worst_lo, worst_hi])


func _run() -> void:
	# West: a timber trestle
	await _open("west", 13, 1)
	_check(battle.view3d.bridge != null, "a West bridge battle builds the bridge in the view")
	var hi = _make(0)
	_check(hi != null, "the High bridge builds")
	if hi == null:
		quit(1)
		return
	_checks(hi, "West")
	_check(not hi.stone and hi.bents.size() >= 2, "West: a timber trestle, %d bents" % hi.bents.size())
	_check(hi.tris > 0 and hi.tris < 1500, "West: %d triangles (under 1500)" % hi.tris)
	var lo = _make(1)
	_check(lo != null and lo.tris < hi.tris and lo.bents.size() < hi.bents.size(), "Low is lighter (%d triangles, %d bents against %d, %d)" % [lo.tris, lo.bents.size(), hi.tris, hi.bents.size()])
	var again = _make(0)
	_check(again != null and again.mesh_sig == hi.mesh_sig and again.tris == hi.tris, "the same seed builds the same bridge twice")
	var sd: int = battle.sim.seed_value
	battle.sim.seed_value = sd + 1
	var other = _make(0)
	battle.sim.seed_value = sd
	_check(other != null and other.mesh_sig != hi.mesh_sig, "another seed another bridge (tones)")
	# Rome: stone piers, another river
	await _open("rome", 14, 1)
	var rb = _make(0)
	_check(rb != null, "a Rome bridge battle builds a bridge")
	if rb != null:
		_checks(rb, "Rome")
		_check(rb.stone and rb.bents.size() >= 2 and rb.tris < 1500, "Rome: stone piers, %d of them, %d triangles" % [rb.bents.size(), rb.tris])
		var rl = _make(1)
		_check(rl != null and rl.tris < rb.tris, "Rome Low is lighter (%d against %d triangles)" % [rl.tris if rl != null else -1, rb.tris])
	# No bridge on a ford, none on a map without a river
	await _open("rome", 13, 0)
	_check(battle.view3d.bridge == null and _make(0) == null, "a ford battle builds no bridge")
	battle.queue_free()
	await _f(2)
	battle = Battle.new()
	battle.scenario_id = "battle_2000"
	battle.seed_value = 7
	battle.dive = false
	root.add_child(battle)
	await _f(4)
	_check(battle.view3d != null and battle.view3d.bridge == null and _make(0) == null, "no bridge without a river crossing")
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
