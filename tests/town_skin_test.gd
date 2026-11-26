extends SceneTree
## The towns pass, piece 5: the founding peoples' manner of the Rome pack's towns (TownPlan.SKIN, view only).
## 1. Every exchanged name has its sprite in both atlases: a house at all eight facings, the others at every
##    facing the lookup can ask for (TownPlan.sprite resolves each of the eight).
## 2. An exchanged sprite is not much larger than the piece whose plot it stands on (width in metres at each
##    facing: at most 1.3 times the plan's piece plus half a metre).
## 3. The manner is the founding people's: Athenae Greek, Carthago Punic, Gergovia of the hill peoples, Roma the
##    plan's own; nothing is exchanged in the West pack.
## 4. Piece 7: the Rome pack's harbour (TownPlan.SKIN_PACK: the storehouse, the ship sheds, the pharos) is exchanged in
##    every town of the pack, has a sprite at every facing the plan's piece has, and is not exchanged in the West pack.
const CData := preload("res://campaign/cdata.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
const MinisAtlas := preload("res://game/minis_atlas.gd")


func _initialize() -> void:
	var fails := 0
	var seen := 0
	PackView.use_pack("rome")
	for cul in TownPlan.SKIN:
		var t: Dictionary = TownPlan.SKIN[cul]
		for nm in t:
			var sk := str(t[nm])
			for sname in ["big", "small"]:
				var table: Dictionary = MinisAtlas.SETS[sname]
				for yaw in 8:
					var key := TownPlan.sprite(table, sk, yaw)
					var own := TownPlan.sprite(table, str(nm), yaw)
					if key == "":
						fails += 1
						print("FAIL: no sprite for %s (manner %d, %s atlas, facing %d)" % [sk, cul, sname, yaw])
						continue
					seen += 1
					if str(nm).begins_with("roman_house") and key != "p_%s__y%d" % [sk, yaw]:
						fails += 1
						print("FAIL: the house %s has no sprite of its own at facing %d (%s atlas)" % [sk, yaw, sname])
					if own == "":
						continue
					var e: Array = table[key]
					var o: Array = table[own]
					var w := float(e[2]) / float(e[6])
					var wo := float(o[2]) / float(o[6])
					if w > wo * 1.3 + 0.5:
						fails += 1
						print("FAIL: %s is %.1f m wide at facing %d, the plan's %s is %.1f m (%s atlas)" % [sk, w, yaw, nm, wo, sname])
	# the pack's own exchange (piece 7: the ancient harbour) holds in every town of the Rome pack
	var pk: Dictionary = TownPlan.SKIN_PACK["rome"]
	for nm in pk:
		var sk := str(pk[nm])
		if TownPlan.skin(str(nm), 0) != sk or TownPlan.skin(str(nm), 2) != sk:
			fails += 1
			print("FAIL: %s is not exchanged for %s in the Rome pack" % [nm, sk])
		for sname in ["big", "small"]:
			var table: Dictionary = MinisAtlas.SETS[sname]
			for yaw in 8:
				var key := TownPlan.sprite(table, sk, yaw)
				var own := TownPlan.sprite(table, str(nm), yaw)
				if key == "":
					fails += 1
					print("FAIL: no sprite for %s (%s atlas, facing %d)" % [sk, sname, yaw])
					continue
				seen += 1
				if own != "" and own.ends_with("__y%d" % yaw) and not key.ends_with("__y%d" % yaw):
					fails += 1
					print("FAIL: %s has no sprite of its own at facing %d (%s atlas), the plan's %s has" % [sk, yaw, sname, nm])
	var want := {"attica": 1, "sicilia_or": 1, "zeugitana": 2, "sardinia": 2, "arverni": 3, "samnium": 3, "latium": 0, "campania": 0}
	for k in want:
		var got := TownPlan.skin_of(CData.region_index(str(k)))
		if got != int(want[k]):
			fails += 1
			print("FAIL: %s is drawn in manner %d, expected %d" % [k, got, int(want[k])])
	if TownPlan.skin("temple", 1) != "gk_temple" or TownPlan.skin("temple", 0) != "temple" or TownPlan.skin("hovel", 2) != "hovel":
		fails += 1
		print("FAIL: skin() does not exchange as the table says")
	if TownPlan.skin_of(-1) != 0:
		fails += 1
		print("FAIL: no region must mean the plan's own names")
	PackView.use_pack("west")
	if TownPlan.skin("warehouse", 0) != "warehouse" or TownPlan.skin("lighthouse", 0) != "lighthouse":
		fails += 1
		print("FAIL: the West pack's harbour is exchanged")
	for r in CData.REGIONS.size():
		if TownPlan.skin_of(r) != 0:
			fails += 1
			print("FAIL: a West town (region %d) is exchanged" % r)
			break
	PackView.use_pack("rome")
	print("town_skin_test: %d manners, %d sprite lookups, %d failure(s)" % [TownPlan.SKIN.size(), seen, fails])
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
