extends RefCounted
## Turn resolution: a pure function of (state, the players' submitted
## orders). Whichever client has the last submission runs it (milestone 4)
## and uploads the result; any client given the same inputs computes the same
## state (and state_hash).
##
## Submission (what a client sends for its faction for one turn):
##   {"turn": t, "f": faction, "base": state hash the orders were planned on
##    (informational), "orders": [order, ...]}   (orders: see crules.gd)
##
## resolve_turn(state, submissions) runs, in order:
##   1. players' war declarations and answers to AI proposals;
##   2. players' other orders (build, recruit, merge, split, disband,
##      exchange (also a gift to an allied human's army), arrange; version 5:
##      stance, cancel_move; gifts between the human players: gift_region,
##      buy_region, gift_money and the answers to city offers, accept_offer /
##      decline_offer, checked again here), each faction in faction order,
##      its orders in the order given;
##   3. players' moves, all factions together, by army id; entering a hostile
##      region starts a battle (state version 4: lays siege unless the move's
##      mode is assault), entering a region whose battle started this turn
##      joins it (crules.join_battle; AI moves in step 5 too); version 5:
##      every move (and every army still marching to a stored destination)
##      walks its cheapest path in rounds (crules.execute_moves: blocking,
##      interception, siege / assault on arrival; version 6: cells in rounds,
##      crules.execute_moves6: zones of control, contact battles, sieges by
##      moving onto a city; an army with recruits queued for it this turn
##      is mustering and stays, its stored march kept); then the players' assault,
##      sally and (version 5) siege orders, faction by faction;
##   4. players' proposals, answered by the AI at once (to a player: a team,
##      a letter of marque, an alliance or passage waits for its answer);
##   5. AI factions act in faction order (build, recruit, move; version 5:
##      they plan in faction order, then all AI moves run in rounds; a pack
##      with ships: the fleets' voyages and the flota's first);
##   6. neighbouring armies reinforce the new battles (version 5: armies in
##      the field within a turn's march over land, crules._support_by_range;
##      version 6: within CData.SUPPORT cells, crules._support6);
##   7. battles without a player are resolved by the formula now; battles with
##      a player become pending (phase "battles") and must be resolved
##      (apply_battle) before the next turn can be planned;
##   8. AI diplomacy; end of turn (buildings, recruits, money, replenishment,
##      garrisons, growth; version 10: alliance notices, calls to arms sat
##      out, the fade of trust, trespass and the trespass war, passage
##      lapsing: campaign/cdip.gd end_turn); eliminations and victory; turn + 1;
##   9. (format 8) every faction's fog-of-war memory from its sight now
##      (campaign/csight.gd update_memory; apply_battle does it too).
## A faction that submitted nothing simply holds (turn timeout, later).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const CAI := preload("res://campaign/cai.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CChars := preload("res://campaign/cchars.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CSea := preload("res://campaign/csea.gd")
const CStory := preload("res://campaign/cstory.gd")
const Sight := preload("res://campaign/csight.gd")

const KEEP_EVENTS_TURNS := 2


static func submission(st: Dictionary, f: int, orders: Array) -> Dictionary:
	return {"turn": int(st["turn"]), "f": f, "base": CState.hash_text(st), "orders": orders.duplicate(true)}


## Apply a faction's planned orders to a copy of the state (no moves, no AI,
## no end of turn), for the planning view: treasury after spending, queued
## recruits and buildings, merged, split and exchanged armies. Returns
## {state, errors [[order index, reason]], moves [[army, to, mode, persist]]
## (version 6: [[army, dest cell, mode, persist, tgt, join]])}. Move,
## assault, sally and siege orders are only validated.
static func preview(st: Dictionary, f: int, orders: Array) -> Dictionary:
	CData.use_state(st)
	var s := CState.copy(st)
	var errors: Array = []
	var moves: Array = []
	var fmoves: Array = []  # fleets (a pack with ships): [[fleet, dest cell, tgt, persist]]
	for pass_i in 2:
		for i in orders.size():
			var o: Dictionary = orders[i]
			var t := str(o.get("t", ""))
			var first := t == "war" or t == "answer"
			if (pass_i == 0) != first:
				continue
			if t == "fmove":
				var whyf := CRules.apply_order(s, f, o)
				if whyf != "":
					errors.append([i, whyf])
				else:
					fmoves.append([int(o["fleet"]), CGrid.at(int(o.get("x", -1)), int(o.get("y", -1))), int(o.get("tgt", -1)),
						int(o.get("persist", 0))])
				continue
			if t == "fraid" or t == "fblockade" or t == "fdock":
				# (lanes) a voyage to the station: planned like an fmove
				var whys := CRules.apply_order(s, f, o)
				if whys != "":
					errors.append([i, whys])
				else:
					fmoves.append([int(o["fleet"]), int(CSea.station_plan(s, f, o)["dest"]), -1, 1])
				continue
			if t == "move":
				var why := CRules.apply_order(s, f, o)
				if why != "":
					errors.append([i, why])
				elif CState.grid_on(s):
					var a6 := CState.army(s, int(o["army"]))
					moves.append([int(o["army"]), CRules.order_cell(s, a6, o), int(o.get("mode", CData.MODE_SIEGE)),
						int(o.get("persist", 0)), int(o.get("tgt", -1)), int(o.get("join", -1))])
				else:
					moves.append([int(o["army"]), int(o["to"]), int(o.get("mode", CData.MODE_SIEGE)), int(o.get("persist", 0))])
				continue
			var why2 := CRules.apply_order(s, f, o)
			if why2 != "":
				errors.append([i, why2])
	var out := {"state": s, "errors": errors, "moves": moves}
	if s.has("fleets"):
		out["fmoves"] = fmoves
	return out


static func resolve_turn(st_in: Dictionary, submissions: Array) -> Dictionary:
	CData.use_state(st_in)
	var st := CState.copy(st_in)
	if str(st["phase"]) != "plan":
		push_warning("resolve_turn: phase is %s" % st["phase"])
		return st
	if CStory.blocked(st):
		push_warning("resolve_turn: story choices are waiting")
		return st
	var turn := int(st["turn"])
	# Events: keep the last turns' for the summaries.
	var keep: Array = []
	for e in st["events"]:
		if int(e["turn"]) >= turn - KEEP_EVENTS_TURNS + 1:
			# Version 6 step logs: only the last turn's (the replay).
			if str(e.get("k", "")) == "moves" and int(e["turn"]) < turn:
				continue
			keep.append(e)
	st["events"] = keep
	CRules.fix_positions(st)  # (2026-11-09) an army's region follows its cell (repairs older saves)
	CRules.clear_fell(st)  # (2026-11-12, version 10) "fell back this turn" stamps of earlier turns dropped
	var subs: Array = []
	for s in submissions:
		if int(s.get("turn", -1)) == turn and CState.is_human(st, int(s["f"])) and CState.alive(st, int(s["f"])):
			subs.append(s)
	subs.sort_custom(func(a, b): return int(a["f"]) < int(b["f"]))
	# 1-2. Declarations and answers, then the other non-move orders.
	for pass_i in 2:
		for s in subs:
			var f := int(s["f"])
			for o in s["orders"]:
				var t := str(o.get("t", ""))
				if t == "move" or t == "propose" or t == "assault" or t == "sally" or t == "siege" or t == "fmove" \
						or t == "fraid" or t == "fblockade" or t == "fdock":
					continue
				if (t == "war" or t == "answer") != (pass_i == 0):
					continue
				var why := CRules.apply_order(st, f, o)
				if why != "":
					CRules.event(st, {"k": "order_failed", "f": f, "order": o, "why": why})
	CRules.check_sieges(st)
	# 3. Moves (mode: lay siege by default, or assault).
	var moves: Array = []
	var seen := {}
	for s in subs:
		for o in s["orders"]:
			if str(o.get("t", "")) == "move":
				var id := int(o.get("army", -1))
				if seen.has(id):
					continue
				seen[id] = 1
				moves.append([id, int(o.get("to", -1)), int(s["f"]), int(o.get("mode", CData.MODE_SIEGE))])
	moves.sort_custom(func(a, b): return a[0] < b[0])
	if CFleet.on(st):
		# Fleets sail first (a pack with ships): the players' voyages, then
		# their stored ones; troops landed this turn stay where they land.
		var fm: Array = []
		var fseen := {}
		for s in subs:
			for o in s["orders"]:
				if str(o.get("t", "")) == "fmove" and not fseen.has(int(o.get("fleet", -1))):
					fseen[int(o.get("fleet", -1))] = 1
					fm.append([int(o.get("fleet", -1)), CGrid.at(int(o.get("x", -1)), int(o.get("y", -1))), int(s["f"]),
						int(o.get("persist", 0)), int(o.get("tgt", -1))])
		for s in subs:
			for o in s["orders"]:
				var to := str(o.get("t", ""))
				if (to == "fraid" or to == "fblockade" or to == "fdock") and not fseen.has(int(o.get("fleet", -1))):
					# (lanes) sail to the station and hold it: a stored voyage (nothing to sail when already there)
					fseen[int(o.get("fleet", -1))] = 1
					var sp := CSea.station_plan(st, int(s["f"]), o)
					if sp.has("why"):
						CRules.event(st, {"k": "order_failed", "f": int(s["f"]), "order": o, "why": str(sp["why"])})
						continue
					var sfl := CFleet.fleet(st, int(o["fleet"]))
					if int(sp["dest"]) == CFleet.cell(sfl):
						if to == "fdock":
							CFleet.apply_order(st, int(s["f"]), o)  # (Docking) at the dock: docks at once
						else:
							sfl.erase("in")  # (Docking) holding a station casts off
							CFleet.apply_order(st, int(s["f"]), {"t": "fcancel", "fleet": int(o["fleet"])})
					else:
						fm.append([int(o["fleet"]), int(sp["dest"]), int(s["f"]), 1, -1,
							int(o.get("r", -1)) if to == "fdock" else -1])
		for fl in CFleet.fleets(st):
			if not fseen.has(int(fl["id"])) and CState.is_human(st, int(fl["f"])) and fl.has("dest_x"):
				var vy := CFleet.voyage(fl)
				fm.append([int(fl["id"]), int(vy[0]), int(fl["f"]), 1, int(vy[1]), int(fl.get("dk", -1))])
		fm = _defer_boarding_fleets(st, subs, fm)
		CFleet.execute_moves(st, fm)
	if CState.grid_on(st):
		# Version 6: cells and targets; the players' armies still marching to
		# a stored destination (or after a target) carry on.
		var mv6: Array = []
		for s in subs:
			for o in s["orders"]:
				if str(o.get("t", "")) == "move" and _first_move(mv6, int(o.get("army", -1))):
					var a6 := CState.army(st, int(o.get("army", -1)))
					if a6.is_empty():
						continue
					mv6.append([int(a6["id"]), CRules.order_cell(st, a6, o), int(s["f"]), int(o.get("mode", CData.MODE_SIEGE)),
						int(o.get("persist", 0)), int(o.get("tgt", -1)), int(o.get("join", -1)), int(o.get("fleet", -1))])
		for a in st["armies"]:
			if not seen.has(int(a["id"])) and CState.is_human(st, int(a["f"])) and (int(a.get("dest_x", -1)) >= 0 or int(a.get("tgt", -1)) >= 0):
				var dc := CGrid.at(int(a["dest_x"]), int(a["dest_y"]))
				mv6.append([int(a["id"]), dc, int(a["f"]), int(a["mode"]), 1, int(a.get("tgt", -1)), int(a.get("dest_army", -1)), int(a.get("dest_fleet", -1))])
		CRules.execute_moves6(st, mv6)
		CFleet.board_on_arrival(st)
		moves = []
	elif CState.moves_on(st):
		# Version 5: the orders, plus the players' armies still marching to a
		# stored destination, walk their paths in rounds.
		var mv: Array = []
		for s in subs:
			for o in s["orders"]:
				if str(o.get("t", "")) == "move" and _first_move(mv, int(o.get("army", -1))):
					mv.append([int(o.get("army", -1)), int(o.get("to", -1)), int(s["f"]), int(o.get("mode", CData.MODE_SIEGE)),
						int(o.get("persist", 0))])
		for a in st["armies"]:
			if int(a.get("dest", -1)) >= 0 and CState.is_human(st, int(a["f"])) and not seen.has(int(a["id"])):
				mv.append([int(a["id"]), int(a["dest"]), int(a["f"]), int(a["mode"]), 1])
		CRules.execute_moves(st, mv)
		moves = []
	for m in moves:
		var a := CState.army(st, m[0])
		if a.is_empty() or int(a["f"]) != int(m[2]):
			continue
		var why := CRules.execute_move(st, a, m[1], m[3])
		if why != "":
			CRules.event(st, {"k": "move_failed", "f": int(m[2]), "army": int(m[0]), "to": int(m[1]), "why": why})
	# 3b. Assaults and sallies (version 4) and sieges (version 5), faction by faction.
	for s in subs:
		var f := int(s["f"])
		for o in s["orders"]:
			var t := str(o.get("t", ""))
			if t != "assault" and t != "sally" and t != "siege":
				continue
			var r := int(o.get("r", -1))
			var why := ""
			if t == "assault":
				why = CRules.order_assault(st, f, r)
			elif t == "sally":
				why = CRules.order_sally(st, f, r)
			else:
				why = CRules.order_siege(st, f, r)
			if why != "":
				CRules.event(st, {"k": "order_failed", "f": f, "order": o, "why": why})
	# 4. Proposals.
	for s in subs:
		var f := int(s["f"])
		for o in s["orders"]:
			if str(o.get("t", "")) != "propose":
				continue
			var g := int(o.get("to", -1))
			var what := str(o.get("what", ""))
			if CRules.check_proposal(st, f, g, what) != "":
				continue
			if CState.is_human(st, g):
				if what == "team" or what == "marque" or what == "alliance" or what == "passage":  # a player answers it next turn
					CRules.post_proposal(st, f, g, what)
				continue
			if CAI.accepts(st, f, g, what):
				CRules.apply_agreement(st, f, g, what)
			else:
				CRules.event(st, {"k": "refused", "from": g, "to": f, "what": what})
	CRules.check_sieges(st)
	# 5. AI factions (version 5: they plan, then their moves run in rounds).
	var ai_moves: Array = []
	var ai_fleet: Array = []
	for f in CState.nf():
		CAI.act(st, f, ai_moves, ai_fleet)
	if CStory.on(st):
		CStory.actor_moves(st, ai_fleet)  # (a story campaign) the story's own fleets
	CSea.flota_moves(st, ai_fleet)  # (N2) the treasure fleet sails by the rules
	CFleet.execute_moves(st, ai_fleet)
	if CState.grid_on(st):
		CRules.execute_moves6(st, ai_moves)
	elif CState.moves_on(st):
		CRules.execute_moves(st, ai_moves)
	CRules.check_sieges(st)
	# 6-7. Reinforcements; formula for AI-only battles.
	for b in st["battles"]:
		if int(b.get("new", 0)) != 0:
			CRules.add_reinforcements(st, b)
			CFleet.mark_shore(st, b)  # (2026-11-05) the fleets supporting the shore of its region
			b.erase("new")
	var ai_only: Array = []
	for b in st["battles"]:
		if CRules.battle_humans(st, b).is_empty():
			ai_only.append(int(b["id"]))
	for bid in ai_only:
		var b := CState.battle(st, bid)
		if not b.is_empty():
			CRules.apply_outcome(st, bid, CBattle.formula(st, b))
	# 8. Diplomacy, economy, end conditions.
	for f in CState.nf():
		CAI.diplomacy(st, f)
	CRules.end_of_turn(st)
	CRules.process_leaving(st)
	CRules.check_eliminations(st)
	CChars.sweep(st)
	CRules.check_victory(st)
	st["turn"] = turn + 1
	if CStory.on(st):
		CStory.end_turn(st)  # (a story campaign) pressures, actors, events; its ending when the game is over
	if str(st["phase"]) != "over":
		st["phase"] = "battles" if not (st["battles"] as Array).is_empty() else "plan"
	Sight.update_memory(st)  # (format 8) every faction remembers what it sees now
	return st


static func _first_move(mv: Array, id: int) -> bool:
	for m in mv:
		if int(m[0]) == id:
			return false
	return true


## Resolve pending battle `bid` with an outcome (from the sim via
## cbattle.outcome_from_result, or the formula). Returns the new state.
static func apply_battle(st_in: Dictionary, bid: int, outcome: Dictionary) -> Dictionary:
	CData.use_state(st_in)
	var st := CState.copy(st_in)
	var sto := CStory.before_battle(st, bid)  # ({} unless a story campaign)
	CRules.apply_outcome(st, bid, outcome)
	CStory.battle_done(st, sto)
	Sight.update_memory(st)  # (format 8) what the battle's side now sees
	return st


## Pending battles involving faction f (or any player if f < 0).
static func pending_for(st: Dictionary, f: int = -1) -> Array:
	var out: Array = []
	for b in st["battles"]:
		var hs := CRules.battle_humans(st, b)
		if (f < 0 and not hs.is_empty()) or hs.has(f):
			out.append(b)
	return out


## A fleet does not sail in a turn in which one of its owner's armies marches to
## board it (a march with "fleet" this turn, or a stored dest_fleet one): the
## voyage is stored instead (the fleet sails next turn, once the army is
## aboard) and the event fleet_waits is recorded. Returns the moves left.
static func _defer_boarding_fleets(st: Dictionary, subs: Array, fm: Array) -> Array:
	if not CState.grid_on(st) or fm.is_empty():
		return fm
	# [fleet id, faction, army id] of every boarding march, in array order.
	var marchers: Array = []
	for s in subs:
		for o in s["orders"]:
			if str(o.get("t", "")) == "move" and int(o.get("fleet", -1)) >= 0:
				var a := CState.army(st, int(o.get("army", -1)))
				if not a.is_empty() and int(a["f"]) == int(s["f"]):
					marchers.append([int(o["fleet"]), int(s["f"]), int(a["id"])])
	for a in st["armies"]:
		if int(a.get("dest_fleet", -1)) >= 0 and int(a.get("dest_x", -1)) >= 0 and CState.is_human(st, int(a["f"])):
			marchers.append([int(a["dest_fleet"]), int(a["f"]), int(a["id"])])
	if marchers.is_empty():
		return fm
	var kept: Array = []
	for m in fm:
		var army := -1
		for w in marchers:
			if int(w[0]) == int(m[0]) and int(w[1]) == int(m[2]):
				army = int(w[2])
				break
		var fl := CFleet.fleet(st, int(m[0]))
		if army < 0 or fl.is_empty() or int(fl["f"]) != int(m[2]):
			kept.append(m)
			continue
		if not fl.has("dest_x") or CFleet.voyage(fl)[0] != int(m[1]):
			# Store the voyage so it is not lost (a stored one to the same cell is kept as it is).
			fl.erase("tgt")
			fl.erase("join")
			fl.erase("dk")
			fl["dest_x"] = CGrid.cx(int(m[1]))
			fl["dest_y"] = CGrid.cy(int(m[1]))
			if m.size() > 4 and int(m[4]) >= 0:
				fl["tgt"] = int(m[4])
			if m.size() > 5 and int(m[5]) >= 0:
				fl["dk"] = int(m[5])
		CRules.event(st, {"k": "fleet_waits", "f": int(m[2]), "fleet": int(m[0]), "army": army})
	return kept
