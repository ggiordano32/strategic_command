extends SceneTree
## The unit melee doctrine (CLAUDE.md "Rule for unit rows: every unit says how it fights hand to hand";
## docs/design/battle_sim.md "Unit melee doctrine (as built, 2026-11-15)"), headless:
##   godot --headless --script res://tests/doctrine_test.gd
## Fails when any unit row (both packs, every tier, engines, beasts, characters, ships) does not state
## its doctrine itself (UT.MEL_FIELDS: DEFAULTS never stand in), names a value outside UT.MEL_KINDS /
## MEL_FRONTS / FB_KINDS, or states a fallback the sim cannot apply (fb_pct under 100 without arm_out),
## when the doctrine table in the design doc lacks a row for a unit type, and when one of the owner's
## decisions (2026-11-14, ~/.cache/sc_line/units.md F) is no longer in the data or the sim's tables.
const UT := preload("res://sim/unit_types.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const DOC := "res://docs/design/battle_sim.md"
const SECTION := "### Unit melee doctrine"

var _ok := true


func _check(c: bool, what: String) -> void:
	if not c:
		_ok = false
		print("FAIL: ", what)


## Problems with one row's doctrine ("" when it states it fully and plainly).
static func row_problem(row: Dictionary) -> String:
	for k in UT.MEL_FIELDS:
		if not row.has(k):
			return "no %s" % k
	if not UT.MEL_KINDS.has(str(row["mel_kind"])):
		return "unknown mel_kind %s" % row["mel_kind"]
	if not UT.STREET_KINDS.has(str(row["mel_street"])):
		return "unknown mel_street %s" % row["mel_street"]
	if not UT.MEL_FRONTS.has(str(row["mel_front"])):
		return "unknown mel_front %s" % row["mel_front"]
	if not UT.FB_KINDS.has(str(row["fb_kind"])):
		return "unknown fb_kind %s" % row["fb_kind"]
	if typeof(row["fb_pct"]) != TYPE_INT or typeof(row["edge_pct"]) != TYPE_INT:
		return "fb_pct / edge_pct not integers"
	var fp := int(row["fb_pct"])
	var ep := int(row["edge_pct"])
	if fp < 1 or fp > 100:
		return "fb_pct %d outside 1-100" % fp
	if ep < 0 or ep > 30:
		return "edge_pct %d outside 0-30" % ep
	var arm := int(row.get("arm_out", 0))
	if arm == 0 and fp != 100:
		return "fb_pct %d without arm_out (the sim would apply nothing)" % fp
	if arm != 0 and (fp >= 100 or str(row["fb_kind"]) == "same" or str(row["fb_kind"]) == "none"):
		return "arm_out with no fallback weapon (fb_kind %s, fb_pct %d)" % [row["fb_kind"], fp]
	if arm != 0 and not row.has("sec_attack"):
		return "arm_out with no sec_* weapon"
	if ep > 0 and not ["sword", "close", "skirm"].has(str(row["mel_kind"])):
		return "an edge on a row that is neither a sword line nor a close fighter"
	return ""


func _initialize() -> void:
	# 1. Every row states its doctrine.
	var bad := 0
	for t in UT.count():
		var p := row_problem(UT.TYPES[t])
		if p != "":
			bad += 1
			print("FAIL: row %s: %s" % [UT.key_of(t), p])
	_check(bad == 0, "%d rows without a full doctrine" % bad)
	# The checker itself: DEFAULTS do not satisfy it, an unknown value is caught.
	_check(row_problem({"key": "x", "attack": 10}) != "", "a bare row passes")
	var fake: Dictionary = UT.TYPES[UT.index_of("heavy")].duplicate()
	fake["mel_front"] = "halberd"
	_check(row_problem(fake) != "", "an unknown front-rank weapon passes")
	for k in UT.MEL_FIELDS:
		_check(not UT.DEFAULTS.has(k) or k == "fb_pct" or k == "edge_pct", "DEFAULTS carry the string field " + k)
	# 2. The owner's decisions (units.md F, 2026-11-14) in the data.
	var musk := UT.index_of("musketeers")
	_check(UT.text(musk, "mel_front") == "bayonet" and UT.stat(musk, "arm_out") == 0 and UT.text(musk, "fb_kind") == "same",
		"musketeers: the bayonet, in any direction")
	_check(UT.text(UT.index_of("musketeers2"), "mel_front") == "bayonet", "veteran musketeers: the bayonet")
	_check(UT.text(UT.index_of("colonial_militia"), "mel_front") == "clubbed_musket", "militia: the clubbed musket")
	_check(UT.text(UT.index_of("grenadiers"), "mel_front") == "hanger", "grenadiers: the hanger")
	_check(UT.text(UT.index_of("marines"), "mel_front") == "cutlass" and UT.text(UT.index_of("ship_marines"), "mel_front") == "cutlass",
		"marines: the cutlass")
	var cut := UT.index_of("cutlass")
	_check(UT.stat(cut, "pistols") == 1 and UT.stat(cut, "pistols") < UT.stat(UT.index_of("buccaneers"), "pistols")
		and (UT.abilities(cut) & (1 << UT.AB_PISTOL)) != 0, "cutlass men: one pistol at contact, fewer than buccaneers")
	_check(UT.text(UT.index_of("canoe_raiders"), "mel_kind") == "close" and UT.text(UT.index_of("canoe_raiders2"), "mel_kind") == "close",
		"canoe raiders: close fighters")
	for k in ["spear", "spear2", "spear3", "hoplites", "picked_hoplites", "triarii", "sacred_band"]:
		var t := UT.index_of(k)
		_check(UT.stat(t, "arm_out") == 1 and UT.text(t, "fb_kind") == "short_sword" and UT.stat(t, "fb_pct") == 55
			and UT.stat(t, "sec_attack") == UT.stat(t, "attack") * 55 / 100 and UT.stat(t, "sec_damage") == mini(24, UT.stat(t, "damage"))
			and UT.stat(t, "sec_defence") == UT.stat(t, "defence")
			and UT.stat(t, "ranks_reach") == 1, "%s: the short sword at 55 %%, one rank reaching" % k)
	for k in ["heavy", "heavy2", "heavy3", "principes", "extraordinarii"]:
		_check(UT.stat(UT.index_of(k), "edge_pct") > 0, "%s: the legionary edge" % k)
	for k in ["scutarii", "gallic_nobles", "rodeleros", "light", "holcan", "javelin", "atlatl"]:
		_check(UT.stat(UT.index_of(k), "edge_pct") == 0, "%s: no edge" % k)
	for k in ["buccaneers", "coureurs", "canoe_raiders", "canoe_raiders2", "cutlass", "native_warriors", "native_warriors2", "maroons", "maroon_vets"]:
		_check(UT.stat(UT.index_of(k), "edge_pct") > 0, "%s: the loose close fighter's edge" % k)
	for k in ["pike", "pike2", "phalangites", "w_pikemen", "w_pikemen2"]:
		var t := UT.index_of(k)
		_check(UT.stat(t, "arm_out") == 1 and UT.stat(t, "arm_turn") > 0 and UT.stat(t, "fb_sec") == 0, "%s: the pike's own sidearm and the flip" % k)
	for k in ["pistoleers", "cuirassiers"]:
		_check(UT.text(UT.index_of(k), "mel_front") == "sword", "%s: the sword hand to hand" % k)
	# 2b. The doctrine in streets (2026-11-28), by key.
	var sbad := 0
	for t in UT.count():
		if not UT.STREET_KINDS.has(UT.text(t, "mel_street")):
			sbad += 1
			print("FAIL: row %s: mel_street %s not in STREET_KINDS" % [UT.key_of(t), UT.text(t, "mel_street")])
	_check(sbad == 0, "%d rows with a mel_street outside STREET_KINDS" % sbad)
	var street_want := {"musketeers": "cover_line", "musketeers2": "cover_line", "pike": "line", "pike2": "line", "phalangites": "line",
		"w_pikemen": "line", "heavy": "line", "principes": "line", "spear": "line", "spear3": "line", "buccaneers": "loose",
		"archer": "loose", "archer2": "loose", "cav": "column", "lancers": "column", "warband": "line", "holcan": "line",
		"cutlass": "loose", "bolt": "crew", "hero_foot": "single", "ship_guns": "none"}
	for k in street_want:
		_check(UT.text(UT.index_of(k), "mel_street") == street_want[k], "%s: in streets %s" % [k, street_want[k]])
	# 3. The sim's tables.
	var sim := BattleSim.new()
	sim.setup({"width_m": 200, "height_m": 200, "ai_sides": [], "units": [
		Scenarios.unit(0, UT.index_of("heavy"), 20, 100, 120, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.index_of("heavy"), 20, 100, 80, Scenarios.FACE_DOWN)], "orders": []}, 1)
	for t in UT.count():
		var want := 1 if UT.key_of(t) == "canoe_raiders" or UT.key_of(t) == "canoe_raiders2" else 0
		if BattleSim.CLOSE_ON == 0:
			want = 0
		_check(sim.t_mclose[t] == want, "%s: close fighter with missiles %d (want %d)" % [UT.key_of(t), sim.t_mclose[t], want])
		var ep := UT.stat(t, "edge_pct") if BattleSim.EDGE_ON != 0 else 0
		var loose := ["close", "skirm"].has(UT.text(t, "mel_kind"))
		_check(sim.t_edge[t] == (ep if UT.text(t, "mel_kind") == "sword" else 0), "%s: edge table" % UT.key_of(t))
		_check(sim.t_wedge[t] == (ep if loose else 0), "%s: woods edge table" % UT.key_of(t))
	# 4. The doctrine table in the design doc: a row for every unit type.
	var f := FileAccess.open(DOC, FileAccess.READ)
	_check(f != null, "cannot read " + DOC)
	if f != null:
		var text := f.get_as_text()
		var a := text.find(SECTION)
		_check(a >= 0, "no section '%s' in the doc" % SECTION)
		if a >= 0:
			var b := text.find("\n### ", a + SECTION.length())
			var sec := text.substr(a, (b - a) if b > 0 else -1)
			var missing: Array[String] = []
			for t in UT.count():
				if sec.find("`%s`" % UT.key_of(t)) < 0:
					missing.append(UT.key_of(t))
			_check(missing.is_empty(), "the doctrine table has no row for: " + ", ".join(missing))
	print("doctrine_test: %d rows" % UT.count())
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
