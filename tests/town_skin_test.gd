extends SceneTree
## The towns pass, piece 5: the founding peoples' manner of the Rome pack's towns (TownPlan.SKIN, view only).
## 1. Every exchanged name has its sprite in both atlases: a house at all eight facings, the others at every
##    facing the lookup can ask for (TownPlan.sprite resolves each of the eight).
## 2. An exchanged sprite is not much larger than the piece whose plot it stands on (width in metres at each
##    facing: at most 1.3 times the plan's piece plus half a metre).
## 3. The manner is the founding people's: Athenae Greek, Carthago Punic, Gergovia of the hill peoples, Roma the
##    plan's own. Piece 9: in the West pack it is the founding nation's (the faction that starts with the region):
##    Port Royal English, Leogane French, Port of Spain Dutch, La Habana and every other town the plan's own.
## 5. Piece 8: a manner's curtain (TownRing.LOOK) keeps the ring's thickness and heights and draws inside the same
##    box as the kind's own look, with and without detail; a palisade and a ring of no manner are untouched.
## 4. Piece 7: the Rome pack's harbour (TownPlan.SKIN_PACK: the storehouse, the ship sheds, the pharos) is exchanged in
##    every town of the pack, has a sprite at every facing the plan's piece has, and is not exchanged in the West pack.
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
const MinisAtlas := preload("res://game/minis_atlas.gd")
const TownRing := preload("res://game/campaign/town_ring.gd")


## The screen box of a ring's drawing (every vertex of every soup).
func _ring_box(cmds: Array) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sp in cmds:
		for q in (sp[2] as PackedVector2Array):
			lo = lo.min(q)
			hi = hi.max(q)
	return Rect2(lo, hi - lo)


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
					if (str(nm).begins_with("roman_house") or str(nm).begins_with("house_") or str(nm).begins_with("adobe_")) and key != "p_%s__y%d" % [sk, yaw]:
						fails += 1
						print("FAIL: the house %s has no sprite of its own at facing %d (%s atlas)" % [sk, yaw, sname])
					# (piece 10) a nation's church stands at every facing, as the plan's own does
					if (str(nm) == "chapel" or str(nm) == "church" or str(nm) == "cathedral") and key != "p_%s__y%d" % [sk, yaw]:
						fails += 1
						print("FAIL: the church %s has no sprite of its own at facing %d (%s atlas)" % [sk, yaw, sname])
					# (piece 11) so do a nation's great house and its warehouse
					if (str(nm) == "mansion" or str(nm) == "warehouse") and int(cul) >= 4 and key != "p_%s__y%d" % [sk, yaw]:
						fails += 1
						print("FAIL: %s has no sprite of its own at facing %d (%s atlas)" % [sk, yaw, sname])
					# (piece 12) a nation's fort piece and its keep have one facing, as the plan's own: every facing asked is that sprite
					if (str(nm) == "fort" or str(nm) == "star_keep") and int(cul) >= 4 and key != "p_%s__y0" % sk:
						fails += 1
						print("FAIL: %s does not resolve to its own sprite at facing %d (%s atlas: %s)" % [sk, yaw, sname, key])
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
	# piece 8: a manner's curtain (TownRing.LOOK) changes what is drawn of a stone ring and nothing else
	for kind in ["stone", "stone_hi"]:
		var base: Dictionary = TownRing.SPEC[kind]
		var ring := {"kind": kind, "seed": 3, "runs": [PackedVector2Array([Vector2(0, 0), Vector2(60, 0), Vector2(60, 40), Vector2(0, 40), Vector2(0, 0)])]}
		for detail in [true, false]:
			var ref := _ring_box(TownRing.cmds(ring, detail, 0))
			for look in TownRing.LOOK:
				var S := TownRing.spec_of(kind, int(look))
				for k in ["t", "hb", "hc", "hm", "mt"]:
					if float(S[k]) != float(base[k]):
						fails += 1
						print("FAIL: look %d changes %s of a %s ring (%s, the kind's is %s)" % [look, k, kind, S[k], base[k]])
				var cm := TownRing.cmds(ring, detail, int(look))
				var bx := _ring_box(cm)
				if cm.is_empty() or (bx.position - ref.position).length() > 1.0 or (bx.size - ref.size).length() > 1.0:
					fails += 1
					print("FAIL: look %d draws a %s ring in another box (%s, the kind's own %s; detail %s)" % [look, kind, bx, ref, detail])
				seen += 1
	if TownRing.spec_of("pal", 3).hash() != (TownRing.SPEC["pal"] as Dictionary).hash() or TownRing.spec_of("stone", 0).hash() != (TownRing.SPEC["stone"] as Dictionary).hash():
		fails += 1
		print("FAIL: a look is laid over a palisade, or over a ring of no manner")
	if TownRing.spec_of("stone", 2).hash() == (TownRing.SPEC["stone"] as Dictionary).hash():
		fails += 1
		print("FAIL: the Punic look does not change a stone ring's spec")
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
	# piece 9: a West town is drawn in its founding nation's manner; every other town is the plan's own
	var want_w := {"port_royal": 4, "sevilla_jamaica": 4, "belize": 4, "leogane": 5, "new_orleans": 5, "port_of_spain": 6, "cumana": 6,
		"havana": 0, "cartagena": 0, "port_de_paix": 0, "tayasal": 0,
		# (since 2026-11-30 England, France and the Dutch start holding Santa Marta, Maracaibo, Coro and La Guaira, which Spain founded: the plan's own)
		"santa_marta": 0, "maracaibo": 0, "coro": 0, "la_guaira": 0}
	for k in want_w:
		var got_w := TownPlan.skin_of(CData.region_index(str(k)))
		if got_w != int(want_w[k]):
			fails += 1
			print("FAIL: %s is drawn in manner %d, expected %d" % [k, got_w, int(want_w[k])])
	var n_w := 0
	for r in CData.REGIONS.size():
		if TownPlan.skin_of(r) != 0:
			n_w += 1
	if n_w != 7:
		fails += 1
		print("FAIL: %d West towns are exchanged, expected the 7 the three nations start with" % n_w)
	if TownPlan.skin("house_s_wh", 4) != "en_house" or TownPlan.skin("house_m_oc", 5) != "fr_house_d" or TownPlan.skin("adobe_sa", 6) != "nl_house_b" \
			or TownPlan.skin("house_s_wh", 0) != "house_s_wh" or TownPlan.skin("quay", 4) != "quay" or TownPlan.skin("fort", 5) != "fort":
		fails += 1
		print("FAIL: skin() does not exchange the West's houses as the table says")
	# piece 10: each nation's chapel, parish church and great church; the Spanish set where no nation founded the town
	for m in [4, 5, 6]:
		var pre := str(["en", "fr", "nl"][m - 4])
		for nm in ["chapel", "church", "cathedral", "mansion", "warehouse"]:
			if TownPlan.skin(nm, m) != "%s_%s" % [pre, nm]:
				fails += 1
				print("FAIL: manner %d draws the %s as %s" % [m, nm, TownPlan.skin(nm, m)])
		# piece 12: the keep inside a star fort
		if TownPlan.skin("star_keep", m) != "%s_keep" % pre:
			fails += 1
			print("FAIL: manner %d draws the star's keep as %s" % [m, TownPlan.skin("star_keep", m)])
	if TownPlan.skin("church", 0) != "church" or TownPlan.skin("cathedral", 0) != "cathedral" or TownPlan.skin("chapel", 0) != "chapel" \
			or TownPlan.skin("mansion", 0) != "mansion" or TownPlan.skin("warehouse", 0) != "warehouse" \
			or TownPlan.skin("fort", 0) != "fort" or TownPlan.skin("star_keep", 0) != "star_keep":
		fails += 1
		print("FAIL: a town of no nation's founding does not keep the plan's own church")
	# piece 12: the forts. The fort piece is drawn as itself only where no star stands for it (Port Royal: the English
	# one); at a star's centre the fort piece is drawn as the keep and the flag is not drawn; a harbour fort has no
	# piece of a nation's own (a star always stands for it)
	if TownPlan.skin("fort", 4) != "en_fort" or TownPlan.skin("fort", 5) != "fort" or TownPlan.skin("fort", 6) != "fort" \
			or TownPlan.skin("harbour_fort", 4) != "harbour_fort" or TownPlan.skin("harbour_fort", 6) != "harbour_fort":
		fails += 1
		print("FAIL: the fort piece is exchanged otherwise than piece 12 says")
	if TownPlan.star_draw("fort") != "star_keep" or TownPlan.star_draw("harbour_fort") != "star_keep" or TownPlan.star_draw("camp_flag") != "" \
			or TownPlan.star_draw("church") != "church":
		fails += 1
		print("FAIL: star_draw() does not put the keep for the fort piece and drop the flag")
	for sname in ["big", "small"]:
		var table: Dictionary = MinisAtlas.SETS[sname]
		var widest := 0.0
		for kn in ["star_keep", "en_keep", "fr_keep", "nl_keep"]:
			var key := TownPlan.sprite(table, kn, 0)
			if key != "p_%s__y0" % kn:
				fails += 1
				print("FAIL: no sprite for the keep %s (%s atlas)" % [kn, sname])
				continue
			seen += 1
			var e: Array = table[key]
			# the keep's foot is a tower of under 3 m radius; with its flag the sprite stays inside the small star's ramparts
			# (the "fuerza" trace at 0.74: 18 m across its bastions) and is taller than the ramparts (7.1 kit metres)
			var w := float(e[2]) / float(e[6])
			var h := float(e[3]) / float(e[6])
			widest = maxf(widest, w)
			if w > 9.0 or h < 12.0:
				fails += 1
				print("FAIL: the keep %s is %.1f m wide and %.1f high in its sprite (%s atlas)" % [kn, w, h, sname])
	# every star of every West town: one fort piece and one flag at its centre, so one keep is drawn and no flag
	var n_star := 0
	var stw: Dictionary = CState.new_campaign("T", 3, [], {}, [], "west")
	for r in CData.region_count():
		for lv in [0, 1, 2]:
			for wl in [1, 2, 3]:
				stw["regions"][r]["level"] = lv
				var got_w2 := false
				for sl in stw["regions"][r]["slots"]:
					if int(sl[0]) == CData.WALLS:
						sl[1] = wl
						got_w2 = true
				if not got_w2:
					stw["regions"][r]["slots"].append([CData.WALLS, wl])
				var pl: Dictionary = TownPlan.plan(stw, r, true)
				for hp in pl.get("hidden", []):
					var n_fort := 0
					var n_flag := 0
					for it in pl["items"]:
						if (it as Array)[0] == hp:
							var d := TownPlan.star_draw(str((it as Array)[1]))
							if d == "star_keep":
								n_fort += 1
							elif d == "":
								n_flag += 1
							else:
								fails += 1
								print("FAIL: %s (level %d, walls %d): %s stands at a star's centre" % [CData.REGIONS[r]["key"], lv, wl, (it as Array)[1]])
					n_star += 1
					if n_fort != 1 or n_flag != 1:
						fails += 1
						print("FAIL: %s (level %d, walls %d): a star with %d fort pieces and %d flags" % [CData.REGIONS[r]["key"], lv, wl, n_fort, n_flag])
	if n_star == 0:
		fails += 1
		print("FAIL: no star fort in any West plan")
	print("  stars checked: %d" % n_star)
	# a nation's star: the ramparts in its manner (TownRing.LOOK_STAR), the kind's thickness and heights, the same box
	var sbase: Dictionary = TownRing.SPEC["star"]
	var sring := {"kind": "star", "seed": 3, "runs": [PackedVector2Array([Vector2(0, 0), Vector2(30, 0), Vector2(30, 30), Vector2(0, 30), Vector2(0, 0)])]}
	for detail in [true, false]:
		var sref := _ring_box(TownRing.cmds(sring, detail, 0))
		for look in TownRing.LOOK_STAR:
			var S2 := TownRing.spec_of("star", int(look))
			for k in ["t", "hb", "hc", "hm", "mt"]:
				if float(S2[k]) != float(sbase[k]):
					fails += 1
					print("FAIL: look %d changes %s of a star ring" % [look, k])
			if S2["face"] == sbase["face"]:
				fails += 1
				print("FAIL: look %d does not change a star ring's face" % look)
			var cm2 := TownRing.cmds(sring, detail, int(look))
			var bx2 := _ring_box(cm2)
			if cm2.is_empty() or (bx2.position - sref.position).length() > 1.0 or (bx2.size - sref.size).length() > 1.0:
				fails += 1
				print("FAIL: look %d draws a star ring in another box (%s, the kind's own %s)" % [look, bx2, sref])
			seen += 1
	for m in [4, 5, 6]:
		if not TownRing.LOOK_STAR.has(m) or TownRing.LOOK.has(m):
			fails += 1
			print("FAIL: manner %d has no star look, or a stone look" % m)
		if TownRing.spec_of("bast", m).hash() != (TownRing.SPEC["bast"] as Dictionary).hash() or TownRing.spec_of("stone", m).hash() != (TownRing.SPEC["stone"] as Dictionary).hash():
			fails += 1
			print("FAIL: manner %d changes a town curtain (piece 12 is the star only)" % m)
	if TownRing.spec_of("star", 0).hash() != sbase.hash() or TownRing.spec_of("star", 2).hash() != sbase.hash():
		fails += 1
		print("FAIL: a star of no nation's founding is not the kind's own")
	PackView.use_pack("rome")
	if TownPlan.skin_of(CData.region_index("attica")) != 1:
		fails += 1
		print("FAIL: back in the Rome pack Athenae is not Greek (the founders' table of the West leaked)")
	print("town_skin_test: %d manners, %d sprite lookups, %d failure(s)" % [TownPlan.SKIN.size(), seen, fails])
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
