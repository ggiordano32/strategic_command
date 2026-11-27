extends SceneTree
## Times the rules' searches a fleet selection and the warm-up run (2026-11-26, speed on the 10 px grid), headless:
##   godot --headless --path . --script res://tests/fleet_reach_time.gd -- --pack=west [--turns=40] [--runs=5]
## Prints each warm-up step's time (CAI.warm_next from a cold pack: largest, total, every step above 4 ms), then
## CFleet.reach (max_t 0 and 10) for every fleet of the starting state and of the state after --turns AI-only turns
## (seed 1077, as tests/campaign_sim.gd plays them): the median of --runs runs of the sum over the fleets, and the
## slowest fleet's median.
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CAI := preload("res://campaign/cai.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CLanes := preload("res://campaign/clanes.gd")

var pack := "rome"
var turns := 40
var runs := 5


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		elif a.begins_with("--turns="):
			turns = int(a.get_slice("=", 1))
		elif a.begins_with("--runs="):
			runs = int(a.get_slice("=", 1))
	CData.use_pack(pack)
	var steps: Array = []
	var tot := 0
	var kinds: Array = []   # per step: its kind (see _kind)
	while true:
		var kind := _kind(CAI._warm_i)
		var t0 := Time.get_ticks_usec()
		var more := CAI.warm_next()
		var us := Time.get_ticks_usec() - t0
		if not more:
			break
		steps.append(us)
		kinds.append(kind)
		tot += us
	var mx := 0
	var mi := -1
	var big: Array = []
	for i in steps.size():
		if steps[i] > mx:
			mx = steps[i]
			mi = i
		if steps[i] > 4000:
			big.append("%d:%.1f" % [i, steps[i] / 1000.0])
	print("WARM %s steps %d largest %.1f ms (step %d) total %.1f ms | over 4 ms: %s" % [pack, steps.size(), mx / 1000.0, mi,
		tot / 1000.0, " ".join(big)])
	for k in ["grid", "sea tables", "land fields", "water fields", "lane tables", "lanes", "exits"]:
		var n := 0
		var lg := 0
		var sm := 0
		for i in steps.size():
			if kinds[i] == k:
				n += 1
				lg = maxi(lg, steps[i])
				sm += steps[i]
		print("KIND %s %-13s steps %4d longest %7.1f ms total %8.1f ms" % [pack, k, n, lg / 1000.0, sm / 1000.0])
	var st := CState.new_campaign("sim", 1077, [], {}, [], pack)
	_time(st, "turn 0")
	for t in turns:
		st = CTurn.resolve_turn(st, [])
	_time(st, "turn %d" % turns)
	quit(0)


## The kind of warm step number i (CAI._warm_i, before the call): the order is CAI.warm_next's.
func _kind(i: int) -> String:
	var nr := CData.region_count()
	var nw := nr if CData.ships_on() else 0
	var nl := CData.SEA_LANES.size()
	if i == 0:
		return "grid"
	if i == 1:
		return "sea tables"
	if i < 2 + nr:
		return "land fields"
	if i < 2 + nr + nw:
		return "water fields"
	if i < 2 + nr + nw + nl:
		return "lane tables" if (i == 2 + nr + nw and CAI._warm_i == i and CLanes._stamp != CData.gen) else "lanes"
	return "exits"


func _time(st: Dictionary, label: String) -> void:
	for max_t in [0, 10]:
		var sums: Array = []
		var per: Array = []  # per fleet, its times over the runs
		var fls: Array = CFleet.fleets(st)
		for fl in fls:
			per.append([])
		for r in runs:
			var s := 0
			for i in fls.size():
				var t0 := Time.get_ticks_usec()
				CFleet.reach(st, fls[i], max_t)
				var us := Time.get_ticks_usec() - t0
				s += us
				per[i].append(us)
			sums.append(s)
		sums.sort()
		var worst := 0
		for p in per:
			p.sort()
			worst = maxi(worst, int(p[p.size() / 2]))
		print("REACH %s %s max_t %d fleets %d sum median %.1f ms slowest fleet %.1f ms" % [pack, label, max_t, fls.size(),
			sums[sums.size() / 2] / 1000.0, worst / 1000.0])
