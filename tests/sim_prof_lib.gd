extends RefCounted
## Test-only per-function profiler for the battle sim (speed pass, 2026-11-13). Nothing in sim/ knows about it:
## make() reads res://sim/battle_sim.gd's source, writes a subclass whose methods wrap the base's (a timer around
## `super.name(...)`, self time = inclusive minus the wrapped callees) and whose step() is the base step's own text
## with the AI's think timed as "AI.think", and compiles it at run time, so it never falls out of step with the sim.
## The wrappers never write sim state (the final state_hash of a profiled run equals a plain run's: sim_prof.gd
## checks it). Static functions and functions in `skip` are not wrapped: their time is their caller's self time.
## A wrapper costs about a microsecond, so very hot helpers belong in `skip` (sim_prof.gd --calib finds them).

const SRC := "res://sim/battle_sim.gd"


## The profiling subclass of BattleSim (a GDScript, call .new()). skip: names not to wrap.
static func make(skip: Dictionary = {}) -> GDScript:
	var src := FileAccess.get_file_as_string(SRC)
	var lines := src.split("\n")
	var out := PackedStringArray()
	out.append("extends \"%s\"" % SRC)
	out.append("var pf_stats := {}")
	out.append("var pf_child := PackedInt64Array()")
	out.append("var pf_names := PackedStringArray()")
	out.append("var pf_edges := {}")
	out.append("func pf_exit(nm: String, t0: int) -> void:")
	out.append("\tvar el := Time.get_ticks_usec() - t0")
	out.append("\tvar n := pf_child.size()")
	out.append("\tvar ch := pf_child[n - 1]")
	out.append("\tpf_child.resize(n - 1)")
	out.append("\tif n > 1:")
	out.append("\t\tpf_child[n - 2] += el")
	out.append("\tvar r: PackedInt64Array = pf_stats.get(nm, PackedInt64Array([0, 0, 0]))")
	out.append("\tr[0] += 1")
	out.append("\tr[1] += el")
	out.append("\tr[2] += el - ch")
	out.append("\tpf_stats[nm] = r")
	out.append("\tpf_names.resize(n - 1)")
	out.append("\tvar ek := (pf_names[n - 2] if n > 1 else \"-\") + \">\" + nm")
	out.append("\tpf_edges[ek] = pf_edges.get(ek, 0) + el")
	out.append("func pf_ai(siege: bool) -> void:")
	out.append("\tvar t0 := Time.get_ticks_usec()")
	out.append("\tpf_child.append(0)\n\tpf_names.append(\"AI.think\")")
	out.append("\tif siege:")
	out.append("\t\tSiegeAI.think(self)")
	out.append("\telse:")
	out.append("\t\tBattleAI.think(self)")
	out.append("\tpf_exit(\"AI.think\", t0)")
	var i := 0
	var n := lines.size()
	while i < n:
		var ln: String = lines[i]
		if not ln.begins_with("func "):
			i += 1
			continue
		# The signature, maybe over several lines.
		var sig := ln
		var j := i
		while not _sig_done(sig):
			j += 1
			sig += " " + lines[j].strip_edges()
		var p0 := sig.find("(")
		var nm := sig.substr(5, p0 - 5).strip_edges()
		var p1 := _close(sig, p0)
		var params := sig.substr(p0 + 1, p1 - p0 - 1)
		var rest := sig.substr(p1 + 1)
		var ret := ""
		var ar := rest.find("->")
		if ar >= 0:
			ret = rest.substr(ar + 2, rest.rfind(":") - ar - 2).strip_edges()
		var args := PackedStringArray()
		for p in _split_top(params):
			var q := p.strip_edges()
			if q == "":
				continue
			var e := q.length()
			for c in [":", "="]:
				var k := q.find(c)
				if k >= 0:
					e = mini(e, k)
			args.append(q.substr(0, e).strip_edges())
		var sup_call := "super.%s(%s)" % [nm, ", ".join(args)]
		if nm == "step":
			# The base step's body, the think calls timed.
			out.append(sig)
			out.append("\tvar pf_t0_ := Time.get_ticks_usec()")
			out.append("\tpf_child.append(0)")
			out.append("\tpf_names.append(\"step\")")
			out.append("\t_pf_step()")
			out.append("\tpf_exit(\"step\", pf_t0_)")
			out.append("func _pf_step() -> void:")
			var k := j + 1
			while k < n and (lines[k].begins_with("\t") or lines[k].strip_edges() == "" or lines[k].begins_with("#")):
				if lines[k].begins_with("\t"):
					out.append(lines[k].replace("SiegeAI.think(self)", "pf_ai(true)").replace(
						"BattleAI.think(self)", "pf_ai(false)"))
				k += 1
			i = k
			continue
		if skip.has(nm):
			i = j + 1
			continue
		out.append(sig)
		out.append("\tvar pf_t0_ := Time.get_ticks_usec()")
		out.append("\tpf_child.append(0)")
		out.append("\tpf_names.append(\"%s\")" % nm)
		if ret == "" or ret == "void":
			out.append("\t" + sup_call)
			out.append("\tpf_exit(\"%s\", pf_t0_)" % nm)
		else:
			out.append("\tvar pf_r_ = " + sup_call)
			out.append("\tpf_exit(\"%s\", pf_t0_)" % nm)
			out.append("\treturn pf_r_")
		i = j + 1
	var gd := GDScript.new()
	gd.source_code = "\n".join(out) + "\n"
	var err := gd.reload()
	if err != OK:
		push_error("sim_prof_lib: the profiling subclass did not compile (%d)" % err)
		FileAccess.open("user://sim_prof_src.gd", FileAccess.WRITE).store_string(gd.source_code)
		return null
	return gd


static func _sig_done(sig: String) -> bool:
	var p0 := sig.find("(")
	if p0 < 0:
		return false
	var p1 := _close(sig, p0)
	return p1 >= 0 and sig.strip_edges().ends_with(":")


static func _close(s: String, p0: int) -> int:
	var d := 0
	for k in range(p0, s.length()):
		var c := s[k]
		if c == "(" or c == "[" or c == "{":
			d += 1
		elif c == ")" or c == "]" or c == "}":
			d -= 1
			if d == 0:
				return k
	return -1


static func _split_top(s: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := 0
	var cur := ""
	for k in s.length():
		var c := s[k]
		if c == "(" or c == "[" or c == "{":
			d += 1
		elif c == ")" or c == "]" or c == "}":
			d -= 1
		if c == "," and d == 0:
			out.append(cur)
			cur = ""
		else:
			cur += c
	out.append(cur)
	return out


## Rows of [name, calls, incl_us, self_us], by self time.
static func rows(sim) -> Array:
	var out: Array = []
	for nm in sim.pf_stats:
		var r: PackedInt64Array = sim.pf_stats[nm]
		out.append([nm, r[0], r[1], r[2]])
	out.sort_custom(func(a, b): return a[3] > b[3])
	return out


## A markdown table of the top `top` rows: ms a tick (self), inclusive, calls a tick, share of the step.
static func table(sim, ticks: int, top: int = 15) -> String:
	var rs := rows(sim)
	var step_us := 0
	if sim.pf_stats.has("step"):
		step_us = sim.pf_stats["step"][1]
	var s := "| function | self ms/tick | share | incl ms/tick | calls/tick |\n|---|---|---|---|---|\n"
	for k in mini(top, rs.size()):
		var r: Array = rs[k]
		s += "| %s | %.3f | %.1f %% | %.3f | %.1f |\n" % [r[0], r[3] / 1000.0 / ticks,
			100.0 * r[3] / maxf(step_us, 1.0), r[2] / 1000.0 / ticks, float(r[1]) / ticks]
	s += "| (step total) | %.3f | 100 %% | | |\n" % [step_us / 1000.0 / ticks]
	return s


## The callees of `parent` by inclusive time: [[name, ms a tick], ...].
static func callees(sim, parent: String, ticks: int) -> Array:
	var out: Array = []
	for k in sim.pf_edges:
		var a: String = k
		if a.begins_with(parent + ">"):
			out.append([a.substr(parent.length() + 1), sim.pf_edges[k] / 1000.0 / ticks])
	out.sort_custom(func(x, y): return x[1] > y[1])
	return out
