extends SceneTree
## The towns' models in the 3D battle view (game/town3d.gd, view3d.gd _town_row; docs/design/art_pipeline.md "Town models in the
## 3D view"): windowed.  godot --path . --script res://tests/town3d_test.gd   (RESULT: PASS / FAIL)
##  - a West town draws every placed piece that has a model as an instance of it (counts per piece match), never also the old mesh
##  - the culture rule: a Rome-pack town draws its builder culture's keys (ro_ gr_ pu_ ce_), a West native town it_ / mi_, no Spanish key
##  - Town3D.force_off (then reset) brings the old meshes back
##  - the palette and the variant of an instance are stable over two rebuilds and three yaws; y scale is 1.0 on every instance
##  - variants are used (more than one house_hip_s variant appears when a town has 6 or more)
##  - the nation that built a town sets its set: Port Royal draws en_ keys (switch off: Spanish), Spanish towns none, French none yet
##  - a West town's plan pieces drawn as a mesh or model (Cartagena's cathedral, bastions, San Felipe) leave no card standing:
##    each landmark row's card code in the kit's 3D rows is 0 (main before 2026-11-16 left them all, view3d._hide_cards)

const BattleKit := preload("res://game/battlekit.gd")
const Dress3D := preload("res://game/dress3d.gd")
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Kit3D := preload("res://game/kit3d.gd")
const KitAtlas := preload("res://game/battlekit_atlas.gd")
const Town3D := preload("res://game/town3d.gd")
const View3D := preload("res://game/view3d.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":   # (the one way every window-only test says so: tools/run_tests.sh counts it as skipped)
		print("SKIP: needs a window")
		quit(0)
		return
	UiScale.load_settings()
	ConfirmOrders.force = "off"
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _open(sc: String, custom := {}) -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	battle = Battle.new()
	battle.scenario_id = sc
	if not custom.is_empty():
		battle.custom_scenario = custom
	battle.seed_value = 7
	battle.dive = false
	root.add_child(battle)
	await _f(4)


func _base(nm: String) -> String:
	return nm.get_slice(".", 0)


## piece -> instances: [placed pieces with a model, new-model instances by base piece, old-mesh instances by piece]
func _count() -> Dictionary:
	var want := {}
	var got_new := {}
	var got_old := {}
	for km in battle.view3d.kit_meshes:
		var k = km["kit"]
		for i in km["inst"]:
			if k.fallen(i):
				continue
			var nm: String = KitAtlas.NAMES[k.i_piece[i]]
			if km["town"] and Town3D.has(nm):
				if nm == "well" and Dress3D.well_replaced(k, i, battle.sim):
					continue   # (High: the dressing draws the plaza's well, not the town model's row)
				want[nm] = int(want.get(nm, 0)) + 1
		for key in km["mmis"]:
			var n: int = (km["mmis"][key] as MultiMeshInstance3D).multimesh.instance_count
			if str(key).begins_with(View3D.TOWN_KEY):
				var b := _base(str(key).substr(View3D.TOWN_KEY.length()))
				if b.begins_with("rk_"):
					continue   # (the outcrops' boulders are not the town's pieces)
				got_new[b] = int(got_new.get(b, 0)) + n
			else:
				got_old[str(key)] = int(got_old.get(str(key), 0)) + n
	return {"want": want, "new": got_new, "old": got_old}


## A campaign town's battle (tests/town3d_shot.gd's: the West pack, level 2, walls 2): its town plan places the landmark pieces.
func _town_scn(key: String, real_seed := false, pack := "west", level := 2) -> Dictionary:
	CData.use_pack(pack)
	var st := CState.new_campaign("t3d", 5, [], {}, [], pack)
	var r := CData.region_index(key)
	st["regions"][r]["level"] = level
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = 2
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, 2])
	var city: Dictionary = load("res://campaign/cbattle.gd").city_dict(st, r)
	var rd: Dictionary = CData.REGIONS[r]
	var terr := {"kind": int(rd["terrain"]), "seed": 7, "forest": int(rd["forest"]) / 2, "ground": int(rd["ground"])}
	if not real_seed:
		city["seed"] = 1   # (a real seed names the region: the nation rule, game/town3d.gd nation_prefix)
	var att: Array = []
	var dfn: Array = []
	if pack == "west":
		for e in Scenarios.WEST_ATT:
			att.append([UT.index_of(str(e[0])), int(e[1]) / 4])
		dfn = att.duplicate(true)
	else:
		for ty in Scenarios.SIEGE_GARRISON:
			dfn.append([ty, 20])
		for e in Scenarios.SIEGE_ARMY:
			att.append([int(e[0]), 20])
	return Scenarios.settlement(city, terr, att, dfn, 1, [0, 1], {})["scenario"]


## [landmark rows drawn as a mesh or model, of them those whose card still stands (a nonzero code in the kit's 3D rows), names]
func _lm_cards() -> Array:
	var n := 0
	var bad := 0
	var names := {}
	for e in battle.view3d.kits:
		var k = e[0]
		var buf: PackedFloat32Array = (e[1] as MultiMeshInstance3D).multimesh.buffer
		for km in battle.view3d.kit_meshes:
			if km["kit"] != k:
				continue
			for lm in km["lm"]:
				n += 1
				names[str(lm[1])] = true
				# (the row's place in the sorted rows found from _ob_order itself, not from the slot table under test)
				for s in k._ob_order.size():
					var it: Array = k._ob_order[s]
					if int(it[0]) == 1 and int(it[1]) == int(lm[0]) and s * 12 + 8 < buf.size() and buf[s * 12 + 8] != 0.0:
						bad += 1
	return [n, bad, names.keys()]


## The model keys drawn (TOWN_KEY stripped) -> instances, and the piece names placed with a model.
func _drawn() -> Dictionary:
	var out := {}
	for km in battle.view3d.kit_meshes:
		for key in km["mmis"]:
			var n: int = (km["mmis"][key] as MultiMeshInstance3D).multimesh.instance_count
			if n > 0 and str(key).begins_with(View3D.TOWN_KEY):
				var k2 := str(key).substr(View3D.TOWN_KEY.length())
				if k2.begins_with("rk_"):
					continue   # (the outcrops' boulders)
				out[k2] = int(out.get(k2, 0)) + n
	return out


func _has_prefixed(pfx: String) -> bool:
	for p in Town3D.pieces():
		if str(p).begins_with(pfx):
			return true
	return false


## A campaign town (real seed) of `key`: its nation prefix by the view's rule, the drawn keys, and the placed pieces' count.
func _nation_town(key: String, label: String, want_pfx: String) -> Dictionary:
	await _open("", _town_scn(key, true))
	var city: Dictionary = (battle.sim.map_info as Dictionary).get("city", {})
	var pfx := Town3D.nation_prefix(city)
	_check(pfx == want_pfx, "%s: nation prefix '%s' (want '%s')" % [label, pfx, want_pfx])
	var d := _drawn()
	var bad_key := 0
	var plain_with_set := []
	for k2 in d:
		if not Town3D.has(str(k2)):
			bad_key += 1
		var b2 := str(k2).get_slice(".", 0)
		if pfx != "" and not b2.begins_with(pfx) and Town3D.has(pfx + b2):
			plain_with_set.append(k2)
	_check(bad_key == 0 and d.size() > 5, "%s: every drawn key exists in the pack (%d keys)" % [label, d.size()])
	return {"pfx": pfx, "drawn": d, "plain": plain_with_set}


## The plaza wells of the open battle that the dressing draws instead of the town model (High, Spanish-built towns).
func _wells_replaced() -> int:
	var n := 0
	for km in battle.view3d.kit_meshes:
		var k = km["kit"]
		for i in km["inst"]:
			if KitAtlas.NAMES[k.i_piece[i]] == "well" and Dress3D.well_replaced(k, i, battle.sim):
				n += 1
	return n


## Fit scales of the last fill stay inside the clamps (houses 0.85 .. 1.2, civic pieces 0.85 .. 1.35).
func _fit_in_clamps(label: String) -> void:
	var worst_lo := 9.0
	var worst_hi := 0.0
	for e in battle.view3d.town_fit_log:
		worst_lo = minf(worst_lo, float(e[1]))
		worst_hi = maxf(worst_hi, float(e[1]))
	_check(worst_lo >= View3D.TOWN_FIT_LO - 0.0001 and worst_hi <= 1.35 + 0.0001 and battle.view3d.town_fit_log.size() > 20,
		"%s: fit scales stay inside the clamps (%.2f .. %.2f, %d rows)" % [label, worst_lo, worst_hi, battle.view3d.town_fit_log.size()])
	var house_ok := true
	for e in battle.view3d.town_fit_log:
		var b3 := str(e[0]).get_slice(".", 0)
		if b3.contains("house"):
			if float(e[1]) < View3D.TOWN_FIT_LO - 0.0001 or float(e[1]) > View3D.TOWN_FIT_HI + 0.0001:
				house_ok = false
	_check(house_ok, "%s: every house's fit is inside 0.85 .. 1.2" % label)


## A flat house's deck fit is the sim's (held_dm = DECK_DM of the piece) as for the Spanish set.
func _decks_ok(label: String) -> void:
	var BK := load("res://game/battlekit.gd")
	var n := 0
	var good := true
	for km in battle.view3d.kit_meshes:
		var k = km["kit"]
		for i in km["inst"]:
			var nm: String = KitAtlas.NAMES[k.i_piece[i]]
			if km["town"] and k.i_bld[i] >= 0 and not k.fallen(i) and BK.DECK_DM.has(nm):
				n += 1
				if int(BK.held_dm.get(k.i_bld[i], -1)) != int(BK.DECK_DM[nm]):
					good = false
	_check(n > 5 and good, "%s: %d held-roof pieces carry the sim's deck height" % [label, n])


## Punic flat roofs of a Rome-pack town: the deck fit is the sim's (held_dm = DECK_DM of the piece), as for the West set.
func _decks_ok_cult(label: String) -> void:
	var BK := load("res://game/battlekit.gd")
	var n := 0
	var good := true
	for km in battle.view3d.kit_meshes:
		var k = km["kit"]
		for i in km["inst"]:
			var nm: String = KitAtlas.NAMES[k.i_piece[i]]
			if km["cult"] and k.i_bld[i] >= 0 and not k.fallen(i) and BK.DECK_DM.has(nm):
				n += 1
				if int(BK.held_dm.get(k.i_bld[i], -1)) != int(BK.DECK_DM[nm]):
					good = false
	_check(n > 3 and good, "%s: %d held-roof pieces carry the sim's deck height" % [label, n])


## "mesh@x,z:culture" of every new instance (a set's lines, sorted), and the worst y scale.
func _snap() -> Array:
	var lines: Array = []
	var worst := 0.0
	for km in battle.view3d.kit_meshes:
		for key in km["mmis"]:
			if not str(key).begins_with(View3D.TOWN_KEY) or str(key).begins_with(View3D.TOWN_KEY + "rk_"):
				continue
			var mm: MultiMesh = (km["mmis"][key] as MultiMeshInstance3D).multimesh
			for j in mm.instance_count:
				var t := mm.get_instance_transform(j)
				worst = maxf(worst, absf(t.basis.y.length() - 1.0))
				lines.append("%s@%.2f,%.2f:%d" % [key, t.origin.x, t.origin.z, int(mm.get_instance_custom_data(j).r)])
	lines.sort()
	return [lines, worst]


func _run() -> void:
	await _f(3)
	_check(Town3D.ok(), "the town models load")
	# (an ArrayMesh holds 256 surfaces at most; the pack is cut into parts past that: every piece must give a mesh)
	var no_mesh := 0
	for pk in Town3D.pieces():
		var pm: ArrayMesh = Town3D.mesh(str(pk))
		if pm == null or pm.get_surface_count() != 1 or pm.get_aabb().size.y <= 0.0:
			no_mesh += 1
	_check(no_mesh == 0, "every piece of the pack gives a mesh (%d pieces, %d without)" % [Town3D.pieces().size(), no_mesh])
	await _open("west_town")
	var c := _count()
	var want: Dictionary = c["want"]
	var n_want := 0
	var same := true
	for nm in want:
		n_want += int(want[nm])
		if int(c["new"].get(nm, 0)) != int(want[nm]):
			same = false
		if c["old"].has(nm):
			same = false
	print("west_town new models: ", c["new"], " old meshes: ", c["old"])
	_check(n_want > 50 and same, "west_town: every placed piece with a model draws as it (%d instances, counts per piece match, no old mesh of them)" % n_want)
	# colour and variant stable across rebuilds and yaws
	var s0 := _snap()
	_check((s0[0] as Array).size() == n_want, "west_town: %d new instances" % (s0[0] as Array).size())
	_check(float(s0[1]) < 0.0001, "west_town: y scale 1.0 on every new instance (worst %.5f)" % float(s0[1]))
	var stable := true
	for yaw in [0.0, 37.0, 120.0, 271.0]:
		BoardView.set_view(deg_to_rad(yaw), 40.0)
		battle.view3d.sync_camera()
		battle.view3d.refresh_kit(true)
		if _snap()[0] != s0[0]:
			stable = false
	battle.view3d.refresh_kit(true)
	if _snap()[0] != s0[0]:
		stable = false
	_check(stable, "west_town: palette and variant of every instance stable over two rebuilds and four yaws")
	BoardView.set_view(0.0, 40.0)
	# palettes and variants spread
	var cul := {}
	var vars := {}
	for line in s0[0]:
		var key := str(line).get_slice("@", 0)
		vars[key] = int(vars.get(key, 0)) + 1
		if key.begins_with(View3D.TOWN_KEY + "house") or key.begins_with(View3D.TOWN_KEY + "shop") or key.begins_with(View3D.TOWN_KEY + "tavern"):
			var cc: String = str(line).rsplit(":", true, 1)[1]
			cul[cc] = int(cul.get(cc, 0)) + 1
	print("variant spread: ", vars, " palettes of houses: ", cul)
	_check(cul.size() == 3, "west_town: houses take all three palettes (%s)" % str(cul))
	# a piece with 6 or more instances and variants in the resource uses more than one of them
	var per := {}
	for key in vars:
		var bs := _base(str(key).substr(View3D.TOWN_KEY.length()))
		if not per.has(bs):
			per[bs] = [0, 0]
		per[bs][0] += int(vars[key])
		per[bs][1] += 1
	var checked := 0
	for bs in per:
		if per[bs][0] >= 6 and Town3D.variants(bs).size() >= 2:
			checked += 1
			_check(per[bs][1] > 1, "west_town: %s uses more than one variant (%d instances, %d variants)" % [bs, per[bs][0], per[bs][1]])
	_check(checked > 0, "west_town: a piece with 6 or more instances and variants was checked (%d)" % checked)
	var fl: Array = battle.view3d.town_fit_log
	var fs := {}
	var hit_lo := 0
	var hit_hi := 0
	for e in fl:
		var b2 := _base(str(e[0]))
		if not fs.has(b2):
			fs[b2] = []
		(fs[b2] as Array).append(float(e[1]))
		if float(e[1]) <= View3D.TOWN_FIT_LO + 0.0001:
			hit_lo += 1
		elif float(e[1]) >= View3D.TOWN_FIT_HI - 0.0001:
			hit_hi += 1
	for b2 in fs:
		var a2: Array = fs[b2]
		var sm := 0.0
		for v in a2:
			sm += v
		print("fit %s: n=%d mean %.2f min %.2f max %.2f" % [b2, a2.size(), sm / a2.size(), a2.min(), a2.max()])
	print("fit: %d instances, %d at the 0.85 clamp, %d at the 1.2 clamp" % [fl.size(), hit_lo, hit_hi])
	# held roofs: the men's deck is the sim's height (held_dm), not scaled with the lot
	var BK := load("res://game/battlekit.gd")
	var decks_ok := true
	var n_decks := 0
	var fall_k = null
	var fall_b := -1
	for km in battle.view3d.kit_meshes:
		var k = km["kit"]
		for i in km["inst"]:
			var nm: String = KitAtlas.NAMES[k.i_piece[i]]
			if km["town"] and k.i_bld[i] >= 0 and not k.fallen(i):
				if BK.DECK_DM.has(nm):
					n_decks += 1
					if int(BK.held_dm.get(k.i_bld[i], -1)) != int(BK.DECK_DM[nm]):
						decks_ok = false
				if fall_b < 0 and nm.begins_with("house_gable") and k.i_bld[i] < k.sim.ob_state.size():
					fall_k = k
					fall_b = k.i_bld[i]
	_check(n_decks > 10 and decks_ok, "west_town: %d held-roof pieces carry the sim's deck height in held_dm" % n_decks)
	# a fallen house leaves the new model out
	var before := 0
	for key in s0[0]:
		before += 1
	if fall_k != null:
		fall_k.sim.ob_state[fall_b] = 1
		fall_k._rubble_changed()
		battle.view3d.refresh_kit()
		var after: int = (_snap()[0] as Array).size()
		_check(after < before, "west_town: a fallen house's model is left out (%d -> %d instances)" % [before, after])
	else:
		_check(false, "west_town: a gable house to bring down")
	# the fallback switch
	Town3D.force_off = true
	Town3D.reset()
	await _open("west_town")
	c = _count()
	var any_new := 0
	for key in c["new"]:
		any_new += int(c["new"][key])
	_check(any_new == 0 and int(c["old"].get("tavern", 0)) > 0, "west_town with force_off: the old meshes are back (old %s)" % str(c["old"]))
	Town3D.force_off = false
	Town3D.reset()
	# A West town's landmark pieces drawn as models leave no card (Cartagena: the cathedral, San Felipe, the bastions)
	var pk := CData.pack
	await _open("", _town_scn("cartagena"))
	var lc := _lm_cards()
	print("cartagena landmark rows drawn as meshes: ", lc[0], " cards left standing: ", lc[1], " ", lc[2])
	_check(int(lc[0]) > 0 and "cv_cathedral" in lc[2] and int(lc[1]) == 0,
		"cartagena: no card stands where a landmark is drawn as a mesh or model (%d rows, %d cards left)" % [lc[0], lc[1]])
	CData.use_pack(pk)
	# The nation that built a town sets its model set (game/town3d.gd nation_prefix, key_for)
	var pr := await _nation_town("port_royal", "port_royal", "en_")
	var d_en: Dictionary = pr["drawn"]
	var n_en_house := 0
	for k2 in d_en:
		if str(k2).begins_with("en_house"):
			n_en_house += int(d_en[k2])
	_check(n_en_house > 20 and "en_cv_cathedral" in d_en, "port_royal: houses (%d) and the civic piece draw en_ keys" % n_en_house)
	_check((pr["plain"] as Array).is_empty(), "port_royal: no plain key where an en_ model exists (%s)" % str(pr["plain"]))
	_fit_in_clamps("port_royal")
	_decks_ok("port_royal")
	var en_total := 0
	for k2 in d_en:
		en_total += int(d_en[k2])
	print("port_royal drawn: ", d_en)
	Town3D.force_nation_off = true
	Town3D.reset()
	var po := await _nation_town("port_royal", "port_royal --no-nation3d", "")
	var n_en2 := 0
	var tot2 := 0
	for k2 in po["drawn"]:
		tot2 += int(po["drawn"][k2])
		if str(k2).begins_with("en_"):
			n_en2 += int(po["drawn"][k2])
	var wr := _wells_replaced()   # (High: the Spanish set's plaza piece is the dressing's, the English town keeps the well model)
	_check(n_en2 == 0 and tot2 + wr == en_total, "port_royal with the switch off: the Spanish keys (%d instances + %d plaza wells the dressing draws, same count as with the set: %d)" % [tot2, wr, en_total])
	_decks_ok("port_royal switch off")
	Town3D.force_nation_off = false
	Town3D.reset()
	var cz := await _nation_town("cartagena", "cartagena", "")
	var any_pfx := 0
	for k2 in cz["drawn"]:
		for px in ["en_", "fr_", "nl_", "pi_"]:
			if str(k2).begins_with(px):
				any_pfx += 1
	_check(any_pfx == 0, "cartagena: a Spanish town draws no en_, fr_, nl_ or pi_ key")
	await _nation_town("havana", "havana", "")
	for rk in [["leogane", "fr_"], ["cumana", "nl_"], ["port_de_paix", "pi_"], ["sevilla_jamaica", "en_"]]:
		var nt := await _nation_town(rk[0], rk[0], rk[1])
		if not _has_prefixed(rk[1]):
			var np := 0
			for k2 in nt["drawn"]:
				if str(k2).begins_with(rk[1]):
					np += 1
			_check(np == 0, "%s: no %s models yet, so the Spanish set draws" % [rk[0], rk[1]])
		else:
			var np2 := 0
			var plain_house := 0
			for k3 in nt["drawn"]:
				if str(k3).begins_with(rk[1]):
					np2 += 1
				elif str(k3).begins_with("house_"):
					plain_house += 1
			_check(np2 > 0 and plain_house == 0, "%s: the %s set draws (%d keys, %d plain house keys)" % [rk[0], rk[1], np2, plain_house])
	# (a lesson's town names no region: no prefix)
	await _open("west_town")
	_check(Town3D.nation_prefix((battle.sim.map_info as Dictionary).get("city", {})) == "", "west_town: a town with no region has no prefix")
	CData.use_pack(pk)
	# The culture rule (2026-11-16): the Rome pack's towns by the builder culture, the West's native towns by the starting owner
	for rc in [["latium", "ro_"], ["attica", "gr_"], ["zeugitana", "pu_"], ["arverni", "ce_"], ["sicilia_or", "gr_"]]:
		await _open("", _town_scn(rc[0], true, "rome"))
		var d := _drawn()
		var other := 0
		var spanish := 0
		var missing := 0
		var mine := 0
		for k2 in d:
			var ks := str(k2)
			if not Town3D.has(ks):
				missing += 1
			if ks.begins_with(str(rc[1])):
				mine += int(d[k2])
			elif ks.length() > 3 and ks[2] == "_" and ks.substr(0, 3) in ["ro_", "gr_", "pu_", "ce_", "it_", "mi_", "en_", "fr_", "nl_", "pi_"]:
				other += 1
			elif not ks.begins_with("lm_") and not ks.begins_with("cv_"):
				spanish += 1
		print(rc[0], " drawn: ", d)
		_check(mine > 10 and other == 0 and spanish == 0 and missing == 0,
			"%s (rome pack): draws %s keys (%d instances), no other prefix (%d), no plain Spanish key (%d), every key in the pack (%d missing)" % [rc[0], rc[1], mine, other, spanish, missing])
		_fit_in_clamps(str(rc[0]))
		if rc[1] == "pu_":
			_decks_ok_cult(str(rc[0]))
		var old_n := 0
		for km in battle.view3d.kit_meshes:
			for key in km["mmis"]:
				if not str(key).begins_with(View3D.TOWN_KEY) and (km["mmis"][key] as MultiMeshInstance3D).multimesh.instance_count > 0:
					for pn in ["house_hip", "house_gable", "house_flat"]:
						if str(key).contains(pn):
							old_n += 1
		_check(old_n == 0, "%s: no house is drawn as the old mesh (%d)" % [rc[0], old_n])
	# The palisade gate (2026-11-16): a timber gate's passage floor was a flat WK_RAMP top row, which the timber shader reads as a
	# vertical face as high as the quad's pixel y (an 8 m slab rising off the screen): no row of a timber gate may be a WK_RAMP top.
	for pg in [["arverni", 0], ["latium", 0]]:
		await _open("", _town_scn(pg[0], true, "rome", int(pg[1])))
		var kg = battle.view3d.kit_meshes[0]["kit"] if not battle.view3d.kit_meshes.is_empty() else battle.city.kit
		var ramp := 0
		var rows_n := 0
		for gr in kg._gate_rows:
			if (gr as Array).size() < 2:
				continue
			for w in range(int(gr[0]), int(gr[0]) + int(gr[1])):
				rows_n += 1
				var code := int(kg._ob_wall[w * 12 + 8]) - BattleKit.WALL_ROW
				if (code & 7) == BattleKit.WK_RAMP:
					ramp += 1
		_check(kg._timber and rows_n > 0 and ramp == 0, "%s level 0: a palisade gate writes no WK_RAMP row (%d rows, %d ramp)" % [pg[0], rows_n, ramp])
	# (the switch off: the old meshes)
	Town3D.force_culture_off = true
	Town3D.reset()
	await _open("", _town_scn("latium", true, "rome"))
	c = _count()
	var any_n := 0
	for key in _drawn():
		any_n += 1
	_check(any_n == 0, "latium with force_culture_off: no model (%d keys)" % any_n)
	Town3D.force_culture_off = false
	Town3D.reset()
	# (a town's own culture: a Greek quarter in a Roman city keeps its set, through the instance's culture)
	await _open("", _town_scn("latium", true, "rome"))
	var k0 = battle.view3d.kit_meshes[0]["kit"]
	_check(Town3D.cult_prefix(k0.lay, 1) == "gr_" and Town3D.cult_prefix(k0.lay, 2) == "pu_" and Town3D.cult_prefix(k0.lay, 4) == "",
		"cult_prefix follows the building's culture (1 gr_, 2 pu_, 4 none)")
	_check(Town3D.key_for_culture("ro_", "well") == "" and Town3D.key_for_culture("", "tavern") == "" and Town3D.key_for_culture("", "lm_byrsa") == "lm_byrsa",
		"key_for_culture: no Spanish fallback, the landmarks' plain keys")
	# the West's native towns
	for rc in [["tayasal", "it_"], ["cabo_gracias", "mi_"]]:
		CData.use_pack("west")
		await _open("", _town_scn(rc[0], true, "west"))
		var dn := _drawn()
		var mine2 := 0
		var oth := 0
		for k2 in dn:
			var ks2 := str(k2)
			if ks2.begins_with(str(rc[1])):
				mine2 += int(dn[k2])
			elif not ks2.begins_with("lm_") and not ks2.begins_with("cv_"):
				oth += 1
		print(rc[0], " drawn: ", dn)
		_check(mine2 > 3 and oth == 0, "%s (west native): draws %s keys (%d instances), no other key (%d)" % [rc[0], rc[1], mine2, oth])
	CData.use_pack(pk)
	for sc in ["siege_city", "tutorial_native"]:
		await _open(sc)
		c = _count()
		var nn := 0
		for key in c["new"]:
			nn += int(c["new"][key])
		var drawn := 0
		for key in c["old"]:
			drawn += int(c["old"][key])
		print(sc, " new: ", c["new"], " old meshes: ", c["old"])
		_check(drawn > 0, "%s: draws (new %d, old %d)" % [sc, nn, drawn])
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
