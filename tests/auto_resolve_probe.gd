extends SceneTree
## Auto-resolve timing and identity probe (2026-11-11):
##   godot --headless --script res://tests/auto_resolve_probe.gd -- --out=FILE [--pct=N] [--only=name] [--frame=R]
## (--frame=R, 2026-11-12: each frame also spends R ms on other work and waits for a 60 Hz vsync, as the card's frame
## does in the game; without it the frames run back to back and the wall time is the sim's alone.)
## Runs the campaign's AutoResolve (game/campaign/auto_resolve.gd) on fixed pending battles (a field, a walls-2
## siege, a West town siege, a West weather field, at three sizes) by calling its _process until it finishes, and
## writes one line a case: men, ticks, wall ms, frames, ms a tick, the outcome hash and the campaign state hash
## after CTurn.apply_battle. The same file runs on an old tree (git archive) to compare lines: they must be equal
## but for the timings. (2026-11-12: the run stops when the battle is decided, so against a tree before that the
## outcome and state differ by design; "stop=how@tick" says where it stopped; tests/auto_decide_probe.gd measures it.)
## --prof (speed pass, 2026-11-13): each case's auto-resolve run (the same build, scale and stop) on the profiling
## subclass of tests/sim_prof_lib.gd; prints the top functions by self time (--prof-md=FILE writes them).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const UT := preload("res://sim/unit_types.gd")
const AutoResolve := preload("res://game/campaign/auto_resolve.gd")

const ROME_MIX := ["heavy", "spear", "heavy", "archer", "cav", "javelin", "heavy2", "spear", "cav", "light"]
const WEST_MIX := ["lancers", "musketeers", "w_pikemen", "musketeers", "rodeleros", "buccaneers", "buccaneers",
	"light_gun", "pistoleers", "cutlass"]

var _cases: Array = []
var _i := 0
var _cur: Node = null
var _out: Array = []
var _only := ""
var _profile := false
var _prof := false
var _prof_md := ""
var _prof_cls: GDScript = null
var _outfile := ""
var _frames := 0
var _t0 := 0
var _st: Dictionary = {}
var _case: Array = []
var _men := 0
var _setup_ms := 0.0
var _render_us := -1             # --frame=R: a frame of R ms of other work, then a 60 Hz vsync wait (the card's real frame)
var _last_us := 0


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_outfile = a.get_slice("=", 1)
		elif a == "--profile":
			_profile = true
		elif a == "--prof":
			_prof = true
		elif a.begins_with("--prof-md="):
			_prof_md = a.get_slice("=", 1)
		elif a.begins_with("--only="):
			_only = a.get_slice("=", 1)
		elif a.begins_with("--frame="):
			_render_us = int(a.get_slice("=", 1)) * 1000
	# name, pack, region, walls (-1 field), weather, pct of full unit size
	for sz in [[1, 35], [2, 118], [3, 235]]:
		_cases.append(["rome_field_%d" % sz[0], "rome", "sicilia_or", -1, "", sz[1]])
		_cases.append(["rome_siege_w2_%d" % sz[0], "rome", "sicilia_or", 2, "", sz[1]])
		_cases.append(["west_town_%d" % sz[0], "west", "havana", 1, "", sz[1]])
		_cases.append(["west_storm_%d" % sz[0], "west", "havana", -1, "storm,summer", sz[1]])


func _state(c: Array) -> Dictionary:
	var pack: String = c[1]
	CData.use_pack(pack)
	var mix: Array = ROME_MIX if pack == "rome" else WEST_MIX
	var r := CData.region_index(str(c[2]))
	var walls: int = c[3]
	var st := CState.new_campaign("b", 77, [], {}, [], pack)
	st["armies"] = []
	st["regions"][r]["owner"] = 1
	st["regions"][r]["gar"] = 0
	CState.set_dip(st, 0, 1, CState.WAR)
	if walls >= 0:
		var got := false
		for sl in st["regions"][r]["slots"]:
			if int(sl[0]) == CData.WALLS:
				sl[1] = walls
				got = true
		if not got:
			st["regions"][r]["slots"].append([CData.WALLS, walls])
	for side in 2:
		var units: Array = []
		for key in mix:
			var cnt := maxi(UT.size_of(UT.index_of(key)) * int(c[5]) / 100, 4)
			units.append({"t": key, "n": cnt})
		var a := {"id": side + 1, "f": side, "r": r, "units": units, "from": -1, "moved": 1, "busy": 1}
		if CState.grid_on(st):
			CState.place(a, CState.ring_cell(r, 0 if side == 0 else 1))
		(st["armies"] as Array).append(a)
	var b := {"id": 1, "r": r, "turn": 5, "att": [1], "def": [2], "att_f": 0, "def_f": 1, "reinf": [],
		"settlement": 0 if walls < 0 else 1, "kind": "field" if walls < 0 else "assault"}
	if str(c[4]) != "":
		b["weather"] = str(c[4])
	st["battles"] = [b]
	return st


func _process(_d: float) -> bool:
	if _cur != null:
		_frames += 1
		if _render_us < 0:
			_cur._process(0.016)
			return false
		var now := Time.get_ticks_usec()
		_cur._process((now - _last_us) / 1000000.0 if _last_us > 0 else 0.016)
		_last_us = now
		if _cur == null:
			return false
		OS.delay_usec(_render_us)
		var into := (Time.get_ticks_usec() - _t0) % 16667
		OS.delay_usec(16667 - into)  # (the next vsync)
		return false
	if _i >= _cases.size():
		if _prof_md != "":
			FileAccess.open(_prof_md, FileAccess.WRITE).store_string("\n".join(_out) + "\n")
		if _outfile != "":
			var f := FileAccess.open(_outfile, FileAccess.WRITE)
			f.store_string("\n".join(_out) + "\n")
			f.close()
		quit(0)
		return true
	_case = _cases[_i]
	_i += 1
	if _only != "" and not str(_case[0]).begins_with(_only):
		return false
	_st = _state(_case)
	if _profile:
		_profile_case()
		return false
	if _prof:
		_prof_case()
		return false
	_frames = 0
	_last_us = 0
	_cur = AutoResolve.new()
	root.add_child(_cur)
	_cur.finished.connect(_done)
	_t0 = Time.get_ticks_usec()
	_cur.start(_st, _st["battles"][0])
	_setup_ms = (Time.get_ticks_usec() - _t0) / 1000.0
	_men = _cur.sim.n
	return false


func _done(outcome: Dictionary) -> void:
	var ms := (Time.get_ticks_usec() - _t0) / 1000.0
	var ticks := int(_cur.sim.tick)
	var oc := outcome.duplicate(true)
	oc.erase("wall_ms")
	var ohash := JSON.stringify(oc).hash()
	var st2 := CTurn.apply_battle(CState.copy(_st), 1, outcome)
	var line := "%s men=%d scale=%d ticks=%d wall_ms=%.0f frames=%d ms_tick=%.2f outcome=%d winner=%d state=%d decided=%d stop=%s@%d simhash=%d setup_ms=%.0f" % [
		_case[0], _men, int(outcome.get("scale", 100)), ticks, ms, _frames, ms / maxi(ticks, 1), ohash,
		int(outcome["winner"]), CState.state_hash(st2), int(_cur.sim.decided_tick), str(_cur.get("stopped")) if str(_cur.get("stopped")) not in ["", "<null>"] else "end",
		int(_cur.get("stop_tick")) if _cur.get("stop_tick") != null else -1, _cur.sim.state_hash(), _setup_ms]
	print(line)
	_out.append(line)
	_cur.queue_free()
	_cur = null
	CData.use_pack("rome")


## --profile: where a tick goes. The whole step, and a duplicate AI think timed every 10th tick (a probe of the AI's
## cost on the live state; the extra call's orders are applied to the same sim, so the result is not the auto-resolve's).
func _profile_case() -> void:
	var CBattle := preload("res://campaign/cbattle.gd")
	var BattleSim := preload("res://sim/battle_sim.gd")
	var built := CBattle.build(_st, _st["battles"][0], -1, 50 if _case[5] > 150 else 100)
	var sim := BattleSim.new()
	sim.setup(built["scenario"], int(built["seed"]))
	var step_us := 0
	var think_us := 0
	var thinks := 0
	var alive_us := 0
	while sim.ended == 0 and sim.tick < 12000:
		var t := Time.get_ticks_usec()
		sim.step()
		step_us += Time.get_ticks_usec() - t
		var t2 := Time.get_ticks_usec()
		sim.alive_count(0)
		sim.alive_count(1)
		alive_us += Time.get_ticks_usec() - t2
		if sim.tick % 10 == 0:
			var t3 := Time.get_ticks_usec()
			if sim.city_on != 0:
				preload("res://sim/siege_ai.gd").think(sim)
			else:
				preload("res://sim/battle_ai.gd").think(sim)
			think_us += Time.get_ticks_usec() - t3
			thinks += 1
	var line := "%s men=%d ticks=%d decided=%d step=%.2f ms/tick, think=%.2f ms/call (%.0f %% of a tick), readout=%.4f ms/tick" % [
		_case[0], sim.n, sim.tick, sim.decided_tick, step_us / 1000.0 / maxi(sim.tick, 1), think_us / 1000.0 / maxi(thinks, 1),
		100.0 * (think_us / maxi(thinks, 1)) / maxf(step_us / maxi(sim.tick, 1), 1.0), alive_us / 1000.0 / maxi(sim.tick, 1)]
	print(line)
	_out.append(line)


## --prof: the case's auto-resolve run (AutoResolve.start's build and scale, its early stop) with the sim swapped for
## the profiling subclass (tests/sim_prof_lib.gd), set up from the same scenario and seed.
func _prof_case() -> void:
	const Lib := preload("res://tests/sim_prof_lib.gd")
	if _prof_cls == null:
		_prof_cls = Lib.make({"obs_kind": 1, "nav_at": 1, "height_at": 1, "gh_at": 1, "veg_bits": 1, "veg_d": 1,
			"files_of": 1, "_base_files": 1, "_xf_dir": 1})
	var ar := AutoResolve.new()
	ar.start(_st, _st["battles"][0])
	var sim = _prof_cls.new()
	sim.setup(ar.built["scenario"], int(ar.built["seed"]))
	ar.sim = sim
	var t0 := Time.get_ticks_usec()
	ar.run_all()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	var ticks: int = maxi(sim.tick, 1)
	var head := "## %s: %d men (scale %d), %d ticks, wall %.0f ms (%.2f ms a tick with the wrappers)" % [_case[0], sim.n,
		ar.scale, sim.tick, ms, ms / ticks]
	print(head)
	var body: String = Lib.table(sim, ticks, 15)
	print(body)
	_out.append(head + "\n\n" + body)
	for par in ["step", "_update_units", "_update_soldiers"]:
		var ln := "  %s >" % par
		var cs: Array = Lib.callees(sim, par, ticks)
		for k in mini(cs.size(), 8):
			ln += " %s %.3f," % [cs[k][0], cs[k][1]]
		print(ln)
		_out.append(ln)
	_out.append("")
	ar.free()
