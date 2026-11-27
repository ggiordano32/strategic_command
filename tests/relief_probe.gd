extends SceneTree
## (2026-11-26, the 10 px grid) Probe of campaign_test's "a lost relief" fixture: Epirus besieges Samnium, Rome's army
## in Latium marches in to relieve it, loses, and falls back (CRules._retreat_plan10). Prints the battle cell, the
## reliever's cell before and after the march, the stored b["app"] and the bearing the retreat uses (turned round for
## beaten defenders), and the ten best candidate cells with their region, d2 to the battle, the friend bonus, the
## bearing bonus and the total; then the same table with the bearing turned (the besiegers' side). Read only.
##   godot --headless --path . --script res://tests/relief_probe.gd
## (runs against any tree with the same rules: --path <other tree> --script <this file's absolute path>)

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const UT := preload("res://sim/unit_types.gd")


func _init() -> void:
	var rome := CData.faction_index("rome")
	var ep := CData.faction_index("epirus")
	var sa := CData.region_index("samnium")
	var st := CState.new_campaign("test", 4242, [rome])
	for a in CState.armies_in(st, sa):
		if CState.friendly(st, int(a["f"]), CState.owner(st, sa)):
			CState.place(a, CGrid.site(sa))
	var ea := _put(st, ep, _far(sa, 4), ["heavy", "heavy", "spear"])
	CRules.execute_moves6(st, [[int(ea["id"]), CGrid.site(sa), ep, CData.MODE_SIEGE, 1, -1]])
	ea["moved"] = 0
	var rel: Dictionary = CState.armies_of(st, rome)[0]
	var rid := int(rel["id"])
	print("cell size s=%d; Samnium site %s; Latium site %s" % [CGrid.s(), _xy(CGrid.site(sa)), _xy(CGrid.site(CData.region_index("latium")))])
	print("reliever %d starts at %s (%s); besieger %d at %s" % [rid, _xy(CState.cell(rel)), _rn(CState.cell(rel)), int(ea["id"]), _xy(CState.cell(ea))])
	var r1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "move", "army": rid, "to": sa}])])
	var rb := CState.battle_at(r1, sa)
	if rb.is_empty():
		print("NO RELIEF BATTLE")
		quit(1)
		return
	var bc := CGrid.at(int(rb["x"]), int(rb["y"]))
	var ra := CState.army(r1, rid)
	var path := ""
	for e in r1.get("events", []):
		if str(e.get("k", "")) == "moves":
			for s in e["steps"]:
				if int(s[0]) == rid:
					path += " %d,%d" % [int(s[1]), int(s[2])]
	print("reliever's steps:%s" % path)
	for e in CRules.besiegers(st, sa):
		print("besieger %d at %s zone_r %d; cheb to the site %d" % [int(e["id"]), _xy(CState.cell(e)), CRules.zone_r(st, e), CGrid.cheb(CState.cell(e), CGrid.site(sa))])
	print("battle cell %s (%s); reliever now %s (%s); kind %s; stored app %d; att %s def %s" % [_xy(bc), _rn(bc),
		_xy(CState.cell(ra)), _rn(CState.cell(ra)), str(rb.get("kind", "")), int(rb.get("app", -1)), str(rb["att"]), str(rb["def"])])
	print("sector(battle, reliever) = %d; sector(battle, reliever's start) = %d" % [CGrid.sector(bc, CState.cell(ra)), CGrid.sector(bc, CState.cell(rel))])
	var app := int(rb.get("app", -1))
	var used := (app + 4) % 8 if app >= 0 else -1
	print("\n== as built: the beaten relief (a defender) uses app (%d + 4) %% 8 = %d" % [app, used])
	_table(r1, ra, bc, used)
	var turned := app
	print("\n== the opposite bearing (app stored as %d; the beaten relief would use %d)" % [(app + 4) % 8, turned])
	_table(r1, ra, bc, turned)
	# What if the relief had stopped at the first step of its march within 1.5 old cells of the battle (where the 20 px
	# march made contact: the old cells were adjacent)?
	var near_c := -1
	for e in r1.get("events", []):
		if str(e.get("k", "")) == "moves":
			for s in e["steps"]:
				var sc := CGrid.at(int(s[1]), int(s[2]))
				if int(s[0]) == rid and near_c < 0 and CGrid.cheb(sc, bc) * 2 <= CGrid.s() * 3:
					near_c = sc
	if near_c >= 0 and near_c != CState.cell(ra):
		var cp := CState.copy(r1)
		var ca := CState.army(cp, rid)
		CState.place(ca, near_c)
		var ap2 := (CGrid.sector(bc, near_c) + 4) % 8
		print("\n== what if: the relief at its first step that near %s (cheb %d to the battle), bearing used %d" % [_xy(near_c), CGrid.cheb(near_c, bc), (ap2 + 4) % 8])
		_table(cp, ca, bc, (ap2 + 4) % 8)
	# The 20 px winner (old cell 89,23 in Latium) at this cell size.
	for dy in CGrid.s():
		for dx in CGrid.s():
			var v := CGrid.at(89 * CGrid.s() + dx, 23 * CGrid.s() + dy)
			print("old 89,23 -> %s %s: cheb to the relief %d (reach %d), cheb to the battle %d, d2 %d" % [_xy(v), _rn(v),
				CGrid.cheb(v, CState.cell(ra)), CGrid.m(CRules.RETREAT_R), CGrid.cheb(v, bc), CGrid.d2(v, bc)])
	var l := CTurn.apply_battle(r1, int(rb["id"]), {"winner": 0, "mode": "fought", "units": [], "garrison_pct": 30})
	var la := CState.army(l, rid)
	print("\napply_battle (relief lost): the relief ends at %s (%s)" % [_xy(CState.cell(la)), _rn(CState.cell(la))])
	quit(0)


## The ten best candidates of _retreat_plan10's land search (the same flood and filters), bearing `app`.
func _table(st: Dictionary, a: Dictionary, bc: int, app: int) -> void:
	var f := int(a["f"])
	var start := CState.cell(a)
	var blk := CRules.block_mask(st, f, bc)
	var zm := CRules.zone_mask(st, f)
	var seen := PackedByteArray()
	seen.resize(CGrid.count())
	seen.fill(0)
	seen[start] = 1
	var q: Array[int] = [start]
	var qi := 0
	var rows: Array = []
	var order := 0
	while qi < q.size():
		var u := q[qi]
		qi += 1
		for k in 8:
			var v := CGrid.at(CGrid.cx(u) + CGrid.DX[k], CGrid.cy(u) + CGrid.DY[k])
			if v < 0 or seen[v] != 0 or CGrid.step_cost(u, v) <= 0 or blk[v] != 0 or CGrid.cheb(v, start) > CGrid.m(CRules.RETREAT_R):
				continue
			seen[v] = 1
			q.append(v)
			var fr := CState.friendly(st, f, CState.owner(st, CGrid.region(v)))
			if zm[v] != 0 or CGrid.cheb(v, bc) < CGrid.m(2) or CGrid.site_region(v) >= 0 or not CRules._line_dry(start, v):
				continue
			var d2 := CGrid.d2(v, bc)
			var fb := CGrid.m2(40) if fr else 0
			var bb := CGrid.m2(20) if app >= 0 and CGrid.sector(bc, v) == app else 0
			rows.append([d2 * 4 + fb + bb, -order, v, d2, fb, bb])
			order += 1
	rows.sort_custom(func(x, y): return x[0] > y[0] or (x[0] == y[0] and x[1] > y[1]))
	print("  %-10s %-12s %6s %6s %6s %6s %7s %4s" % ["cell", "region", "d2", "d2*4", "friend", "bear", "total", "sect"])
	for i in mini(10, rows.size()):
		var rw: Array = rows[i]
		var v := int(rw[2])
		print("  %-10s %-12s %6d %6d %6d %6d %7d %4d" % [_xy(v), _rn(v), int(rw[3]), int(rw[3]) * 4, int(rw[4]), int(rw[5]), int(rw[0]), CGrid.sector(bc, v)])
	# The best Latium cell, if not in the ten.
	for i in rows.size():
		var v := int(rows[i][2])
		if CGrid.region(v) == CData.region_index("latium"):
			print("  best Latium cell: rank %d of %d, %s total %d (bear %d)" % [i + 1, rows.size(), _xy(v), int(rows[i][0]), int(rows[i][5])])
			break


func _xy(c: int) -> String:
	return "%d,%d" % [CGrid.cx(c), CGrid.cy(c)] if c >= 0 else "-"


func _rn(c: int) -> String:
	var r := CGrid.region(c) if c >= 0 else -1
	return str(CData.REGIONS[r]["key"]) if r >= 0 else "-"


func _far(r: int, d: int) -> int:
	var site := CGrid.site(r)
	var dm := CGrid.m(d)
	for c in CGrid.disc(site, dm):
		if CGrid.region(c) == r and CGrid.cheb(c, site) == dm and CGrid.passable(c):
			return c
	return CState.ring_cell(r, 0)


func _put(st: Dictionary, f: int, c: int, units: Array) -> Dictionary:
	var id := CRules.new_army_id(st, f)
	st["factions"][f]["next_army"] = int(st["factions"][f]["next_army"]) + 1
	var us: Array = []
	for t in units:
		us.append({"t": t, "n": UT.size_of(UT.index_of(t))})
	var a := {"id": id, "f": f, "r": CGrid.region(c), "units": us, "from": -1, "moved": 0, "busy": 0}
	CState.place(a, c)
	CRules._insert_army(st, a)
	return CState.army(st, id)
