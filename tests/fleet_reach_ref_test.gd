extends SceneTree
## CFleet.reach against its old code (2026-11-26, the fleet's reach made fast on the 10 px grid), headless:
##   godot --headless --path . --script res://tests/fleet_reach_ref_test.gd [-- --seeds=6 --turns=1,30]
## The old CFleet.reach and the old block_mask are kept below word for word (CFleet's names qualified) as the
## reference. For both packs, the AI-only campaigns of the pinned seeds (1000 + 77 n, n = 0 .. seeds - 1, played as
## tests/campaign_sim.gd plays them) are compared at the listed turns: for every fleet, reach with max_t 0 and 10
## (the callers' values: the selection's ring and the ten-turn shading) element by element, and block_mask with the
## reference's. Prints the fleets compared, how many had enemy zones in their way and how many keep to the coast,
## and the total time of the reference and of the new code. RESULT: PASS when every array is equal.
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")

const INF := 1 << 30
const FLEET_ZONE := 2

var seeds := 6
var at_turns: Array = [1, 30]
var fails := 0
var compared := 0
var zoned := 0
var coastal_n := 0
var us_ref := 0
var us_new := 0


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.get_slice("=", 1))
		elif a.begins_with("--turns="):
			at_turns = []
			for s in a.get_slice("=", 1).split(","):
				at_turns.append(int(s))
	var t0 := Time.get_ticks_msec()
	for pack in ["rome", "west"]:
		CData.use_pack(pack)
		for sd in seeds:
			var st := CState.new_campaign("sim", 1000 + sd * 77, [], {}, [], pack)
			var last: int = at_turns.max()
			for t in last:
				st = CTurn.resolve_turn(st, [])
				if at_turns.has(t + 1):
					_compare(st, "%s seed %d turn %d" % [pack, 1000 + sd * 77, t + 1])
	print("fleets compared %d (each at max_t 0 and 10; %d with enemy zones in the way, %d coastal), turns %s, seeds %d a pack" % [
		compared, zoned, coastal_n, str(at_turns), seeds])
	print("reach total: reference %.1f ms, new %.1f ms; the whole run %.1f s" % [us_ref / 1000.0, us_new / 1000.0,
		(Time.get_ticks_msec() - t0) / 1000.0])
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)


func _compare(st: Dictionary, label: String) -> void:
	for fl in CFleet.fleets(st):
		compared += 1
		if CFleet.coastal(fl):
			coastal_n += 1
		var bm := ref_block_mask(st, int(fl["f"]))
		if bm.has(1):
			zoned += 1
		if CFleet.block_mask(st, int(fl["f"])) != bm:
			fails += 1
			print("FAIL block_mask %s fleet %d" % [label, int(fl["id"])])
		for max_t in [0, 10]:
			var a := Time.get_ticks_usec()
			var r0 := ref_reach(st, fl, max_t)
			var b := Time.get_ticks_usec()
			var r1 := CFleet.reach(st, fl, max_t)
			var c := Time.get_ticks_usec()
			us_ref += b - a
			us_new += c - b
			if r0 != r1:
				fails += 1
				var first := -1
				for i in r0.size():
					if i >= r1.size() or r0[i] != r1[i]:
						first = i
						break
				print("FAIL reach %s fleet %d max_t %d: first difference at cell %d" % [label, int(fl["id"]), max_t, first])


# ---------------------------------------------- the reference: the old code ---

static func ref_block_mask(st: Dictionary, f: int, tgt: int = -1, land_at: int = -1) -> PackedByteArray:
	CFleet.ensure()
	var m := PackedByteArray()
	m.resize(CGrid.count())
	m.fill(0)
	for e in CFleet.fleets(st):
		if int(e["id"]) == tgt or not CState.at_war(st, f, int(e["f"])) or CFleet.docked(e) >= 0 or CFleet.spared(st, f, int(e["f"])):
			continue
		if land_at >= 0 and CGrid.cheb(CFleet.cell(e), land_at) <= CGrid.m(FLEET_ZONE + 1):
			continue
		for c in CGrid.disc_m(CFleet.cell(e), FLEET_ZONE):
			m[c] = 1
	return m


static func ref_reach(st: Dictionary, fl: Dictionary, max_t: int = 0) -> PackedInt32Array:
	CFleet.ensure()
	var n := CGrid.count()
	var out := PackedInt32Array()
	out.resize(n)
	out.fill(-1)
	var full := CFleet.speed(fl)
	if full <= 0 or int(fl.get("moved", 0)) != 0:
		return out
	var block := ref_block_mask(st, int(fl["f"]))
	var wind := CFleet.sails(fl)
	var coast := CFleet.coastal(fl)
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))
	var g := PackedInt32Array()
	g.resize(n)
	g.fill(INF)
	var start := CFleet.cell(fl)
	g[start] = 0
	var heap: Array[int] = [start]
	var cap := (max_t + 1) * full
	while not heap.is_empty():
		var top: int = CGrid._pop(heap)
		var u := top & CGrid.PACK_MASK
		var gu := g[u]
		if top >> CGrid.PACK_BITS != gu:
			continue
		var t := gu / full
		var left := full - (gu - t * full)
		if gu > 0 and gu % full == 0:
			t -= 1
			left = 0
		out[u] = t
		for k in 8:
			var v := CFleet._snb[u * 8 + k]
			if v < 0 or block[v] != 0 or (coast and CFleet._cd[v] > lim):
				continue
			var c := CFleet._cost_w[k] if wind else (10 if k % 2 == 0 else 14)
			var ng := gu + c if left >= c else (t + 1) * full + c
			if ng <= cap and ng < g[v]:
				g[v] = ng
				CGrid._push(heap, ng * CGrid.PACK + v)
	return out
