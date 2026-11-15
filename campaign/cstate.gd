extends RefCounted
## Campaign state: one JSON-serialisable Dictionary (string keys; ints,
## strings, arrays and dictionaries only, no floats, no bools), so a whole
## campaign saves, loads and (milestone 4) uploads as one blob. This file
## creates a new campaign, (de)serialises and hashes the state, and holds the
## read-only queries the rules, the AI and the view share. Rules that change
## the state are in crules.gd.
##
## Determinism: everything is integer; iteration is always over arrays in
## index order; dictionaries are only used for lookups by key, never iterated
## by the rules (JSON load does not keep key order). The state carries its own
## RNG ("rng", xorshift32) used by the rules and the AI.
##
## Format (VERSION 10; version 10 adds trust, alliances and passage (repute, regard, gift,
## passage, fought, regard_log, optional aleaving and called, settings
## ai_alliances; campaign/cdip.gd; migrated with zeros);
## version 9 adds the breached walls (regions[r].breach, optional, absent = 0);
## version 8 adds the fog of war ("fog", factions[f].mem);
## version 7 adds the teams; version 1 has no city_seed, versions 1-2 no builder
## data "built", versions 1-3 no "sieges", versions 1-4 no free movement
## (army mp / dest / mode / stance / idle), versions 1-5 no cells (army x,
## y, dest_x, dest_y, tgt; battle x, y, app); older states are migrated on
## load, see migrate()), all top-level keys:
##   format "strategic_command_campaign", version, name, seed, turn (0 =
##   280 BC summer), phase ("plan" | "battles" | "over"), rng,
##   settings {victory_regions, victory_capitals, turn_timeout_h, autoresolve
##     ("ask" | "auto"), ai_aggression (50-150, %); optional (absent =
##     Average, campaign/cai_profile.gd): ai_battle_skill, ai_campaign_skill
##     (0 Easy, 1 Average, 2 Skilled); version 10: ai_alliances (absent = 1;
##     0: AI factions never propose alliances to one another); version 10:
##     vet (1: veterancy and Retrain; written by new_campaign unless the
##     option says 0; absent = off, so older saves play as they did)},
##   humans [faction ...] (who is a player, sorted; any count; version 6:
##     permanently allied, version 7: allied through "teams" below),
##   teams [team id per faction] (version 7; factions with one id are on one
##     team: friendly, never at war, one victory; see team(), and the
##     "teams" section of crules.gd), optional leaving [[faction, turn it
##     gave notice]] (absent when nobody is leaving),
##   optional pack (the content pack, campaign/data/<pack>.gd; absent =
##     "rome", so a Rome state is the bytes it always was),
##   fog (version 8: 1 on, 0 off; the view shows everything when off; set
##     at creation from settings "fog", default 1),
##   factions [{alive, treasury, next_army, income, upkeep, war_turns;
##     version 8: mem {own [last-known owner per region, -1 never seen],
##     turn [turn of that look per region, -1], mk [last-seen army / fleet
##     markers]} (campaign/csight.gd, written by CSight.update_memory);
##     optional AI profile overrides (absent = the settings / default, see
##     campaign/cai_profile.gd): ai_skill, ai_battle_skill, ai_style (0
##     Cautious, 1 Balanced, 2 Aggressive; written from CData when not
##     Balanced)}] indexed like CData.FACTIONS,
##   dip [n*n] 0 war / 1 peace / 2 trade / 3 allied (team mates; version 10
##     also an alliance between factions on different teams, which includes
##     trade: campaign/cdip.gd); dip_turn [n*n] turn of the last change,
##   version 10 (campaign/cdip.gd, which documents them): repute [n], regard
##     [n*n] (regard[a*n+b]: how a regards b), gift [n*n], passage [n*n] (the
##     turn until which b may cross a's land), fought [n*n], regard_log [n*n]
##     (the last 4 [turn, delta, why] a pair), optional aleaving [[a, b,
##     turn]] (alliance notices) and called [[a, b, c, turn]] (calls to arms
##     a human ally has not answered),
##   regions [{owner (-1 independent), level, growth, slots [[chain, level]],
##     build [chain, level, turns_left] or [], queue [unit keys], gar (garrison
##     strength %), city_seed (the settlement's battle map seed: fixed for
##     good, so a city always looks the same; see default_city_seed),
##     built [[chain, level, culture]...] (version 3: who built what, in
##     order: a building chain's level completing, chain -1 = the settlement
##     growing to that level; the culture of the owner then, MapGen.CUL_*;
##     view only: post-conquest buildings in the owner's style; anything
##     not listed is in the founder's style, see builder_culture)}]
##     indexed like CData.REGIONS,
##   armies [{id, f, r, units [{t: unit key, n: men; optional (absent 0 / none): ak its special
##     ammunition kind (2026-11-02), xp its experience, xb the battles and xk the enemies it has
##     fought and killed (veterancy, 2026-11-06: settings.vet; vet_level), rt a Retrain
##     ordered this turn [tier-2 key, region, price paid] (only during a turn's resolution)}], from (region it came
##     from this turn, -1), moved (0/1), busy (0/1: committed to a battle);
##     version 5: mp (movement points left this turn), dest (-1 or the
##     region it is marching to over several turns), mode (what it does on
##     arriving at dest: MODE_SIEGE, MODE_ASSAULT, MODE_MARCH), stance
##     (STANCE_FIELD, STANCE_GARRISON), idle (turns without moving: the AI);
##     version 6 (the continuous overworld, see grid_on): x, y (its cell on
##     the nav grid, campaign/cgrid.gd; r is then the region of that cell,
##     kept up to date), dest_x, dest_y (-1 or the cell it marches to over
##     several turns), tgt (-1 or the enemy army it pursues), mode (what it
##     does on reaching a hostile settlement: MODE_SIEGE or MODE_ASSAULT),
##     stance (CData.ST_*: default, forced march, fortify, raiding); no
##     "dest"}] sorted by id,
##   battles [pending battle, see crules.gd; version 6: + x, y (its cell),
##     app (compass sector the lead attacker came from); version 10, 2026-11-09: + optional weather (a string,
##     campaign/cweather.gd; absent: a clear day)], next_battle,
##   sieges [{r, f (besieging faction), turn (started), supply (turns of
##     supplies left), held (turns maintained without an assault), from
##     [[army id, region it came from]...]}] sorted by region (version 4;
##     a state without the key plays without sieges, see sieges_on),
##   proposals [{id, from, to, what, turn}] (AI proposals to humans; version
##     10: what "call" (a call to arms) adds vs, the enemy; a
##     city offer between the human players adds kind, r, price, see
##     crules.gd "gifts between players"),
##   next_proposal, events [{turn, k, ...}] (what happened, for the turn
##   summary), winner (-1 none, 1 players won, 0 players lost), stats {}.

const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const UT := preload("res://sim/unit_types.gd")

const FORMAT := "strategic_command_campaign"
const VERSION := 10
## Oldest format this build reads (older states are migrated on load).
const MIN_VERSION := 1

const WAR := 0
const PEACE := 1
const TRADE := 2
const ALLIED := 3
const DIP_NAMES: Array[String] = ["War", "Peace", "Trade", "Allied"]

## AI profile defaults (campaign/cai_profile.gd AVERAGE / BALANCED).
const AI_AVERAGE := 1
const AI_BALANCED := 1

const DEFAULT_SETTINGS := {"victory_regions": 20, "victory_capitals": 3, "turn_timeout_h": 0,
	"autoresolve": "ask", "ai_aggression": 100, "team_regions": 1}
const TIMEOUT_CHOICES := [0, 12, 24, 48, 72]


## A new campaign. humans: faction indices (1 or 2).
## teams: optional team id per faction (index order, nf() ints); absent or
## of the wrong size: the humans on team 0, each AI faction on a team of its
## own (default_teams), exactly the campaign of format 6.
## p_pack: the content pack (CData.use_pack; made the active one).
static func new_campaign(p_name: String, p_seed: int, humans: Array, settings: Dictionary = {}, p_teams: Array = [],
		p_pack: String = "rome") -> Dictionary:
	CData.use_pack(p_pack)
	var n_f := CData.faction_count()
	var st := {"format": FORMAT, "version": VERSION, "name": p_name, "seed": p_seed, "turn": 0,
		"phase": "plan", "winner": -1}
	if p_pack != "rome":
		st["pack"] = p_pack
	var rng := ((p_seed & 0x7FFFFFFF) * 1103515245 + 12345) & 0xFFFFFFFF
	st["rng"] = rng if rng != 0 else 0x5EED
	var s := DEFAULT_SETTINGS.duplicate()
	for k in settings:
		s[k] = settings[k]
	# AI difficulty (campaign/cai_profile.gd): only kept when not Average,
	# so a default campaign is the state it always was (same hash).
	for k in ["ai_battle_skill", "ai_campaign_skill"]:
		if s.has(k) and int(s[k]) == AI_AVERAGE:
			s.erase(k)
	# Deployment phase of real-time battles (seconds; read with a default
	# of none, so no format change): kept only when set.
	if s.has("deploy_time") and int(s["deploy_time"]) == 0:
		s.erase("deploy_time")
	# Battle time limit (seconds; read with a default of 900, the sim's 15
	# minutes, so no format change): kept only when not 900. 36000 s is the
	# "Unlimited" choice (the sim has no unlimited value; 10 hours never ends).
	if s.has("time_limit") and int(s["time_limit"]) in [0, 900]:
		s.erase("time_limit")
	# Whose regions count toward victory: 1 team-mates' too (the rule always
	# was), 0 only the players' own. Kept only when 0 (absent reads as 1),
	# so a default campaign keeps its hash.
	if s.has("team_regions") and int(s["team_regions"]) != 0:
		s.erase("team_regions")
	# AI-AI alliances (version 10): kept only when 0 (absent reads as 1).
	if s.has("ai_alliances") and int(s["ai_alliances"]) != 0:
		s.erase("ai_alliances")
	# The pack's starting treaties (version 10; a story campaign passes 0):
	# not kept in the settings.
	var treaties := int(s.get("treaties", 1)) != 0
	s.erase("treaties")
	# Veterancy (2026-11-06, version 10, CRules.vet_on): 1 unless the option
	# says 0; absent (older saves, the option off) = off.
	if int(s.get("vet", 1)) != 0:
		s["vet"] = 1
	else:
		s.erase("vet")
	# Fog of war (version 8): a top-level key, 1 unless the option says 0.
	st["fog"] = 0 if s.has("fog") and int(s["fog"]) == 0 else 1
	s.erase("fog")
	st["settings"] = s
	var hs: Array = []
	for h in humans:
		hs.append(int(h))
	hs.sort()
	st["humans"] = hs
	var regions: Array = []
	for r in CData.region_count():
		var rd: Dictionary = CData.REGIONS[r]
		regions.append({"owner": -1, "level": int(rd["level"]), "growth": int(CData.GROWTH_TO[int(rd["level"])]),
			"slots": [], "build": [], "queue": [], "gar": 100, "city_seed": default_city_seed(r),
			"built": []})
		var wall_lvl := int(rd["walls"])
		if wall_lvl > 0:
			(regions[r]["slots"] as Array).append([CData.WALLS, wall_lvl])
	var factions: Array = []
	var armies: Array = []
	for f in n_f:
		var fd: Dictionary = CData.FACTIONS[f]
		var fs := {"alive": 1, "treasury": int(fd["treasury"]), "next_army": 1, "income": 0,
			"upkeep": 0, "war_turns": 0}
		if int(fd.get("ai_style", AI_BALANCED)) != AI_BALANCED:
			fs["ai_style"] = int(fd["ai_style"])  # the faction's AI personality (cdata)
		factions.append(fs)
		for key in fd["regions"]:
			var r := CData.region_index(key)
			regions[r]["owner"] = f
			var start: Array = CData.START_TOWN
			var lvl := int(regions[r]["level"])
			if key == fd["capital"]:
				start = CData.START_CAPITAL_CITY if lvl == CData.CITY else CData.START_CAPITAL_TOWN
			elif lvl == CData.CITY:
				start = CData.START_CITY
			elif lvl == CData.VILLAGE:
				start = [[CData.FARM, 1]]
			for b in start:
				if b[0] == CData.MARKET and lvl < CData.CITY and key != fd["capital"]:
					continue
				_add_building(regions[r], int(b[0]), int(b[1]), slot_count(r, lvl))
		for ad in fd["armies"]:
			var units: Array = []
			for k in ad[1]:
				var ty := UT.index_of(k)
				assert(ty >= 0, "unknown unit " + str(k))
				if CData.no_generals and UT.line_of(ty) == "general":
					continue  # (test switch)
				units.append({"t": k, "n": UT.size_of(ty)})
			var na := {"id": f * 100000 + int(fs["next_army"]), "f": f,
				"r": CData.region_index(ad[0]), "units": units, "from": -1, "moved": 0, "busy": 0}
			army_defaults(na)
			# Version 6: in the field next to its settlement.
			place(na, field_cell(int(na["r"])))
			army_defaults6(na)
			armies.append(na)
			fs["next_army"] = int(fs["next_army"]) + 1
	armies.sort_custom(func(a, b): return int(a["id"]) < int(b["id"]))
	st["regions"] = regions
	st["factions"] = factions
	st["armies"] = armies
	var dip_arr: Array = []
	var dip_turn: Array = []
	for i in n_f * n_f:
		dip_arr.append(PEACE)
		dip_turn.append(0)
	st["dip"] = dip_arr
	st["dip_turn"] = dip_turn
	for w in CData.START_WARS:
		set_dip(st, CData.faction_index(w[0]), CData.faction_index(w[1]), WAR)
	if p_teams.size() == n_f:
		var tm: Array = []
		for t in p_teams:
			tm.append(int(t))
		st["teams"] = tm
	else:
		st["teams"] = default_teams(hs)
	# Team mates are allied (the dip matrix keeps it for the record).
	for a in n_f:
		for b in range(a + 1, n_f):
			if int(st["teams"][a]) == int(st["teams"][b]):
				set_dip(st, a, b, ALLIED)
	st["battles"] = []
	st["next_battle"] = 1
	st["sieges"] = []
	st["proposals"] = []
	st["next_proposal"] = 1
	st["events"] = []
	st["stats"] = {"battles": 0, "battles_formula": 0, "battles_auto": 0, "battles_fought": 0}
	if CData.ships_on():
		# Fleets (a pack with ships; campaign/cfleet.gd, loaded here: it preloads this file).
		(load("res://campaign/cfleet.gd") as GDScript).call("init", st)
	# Trust, alliances and passage (version 10), then the pack's starting
	# treaties (after the dip matrix, the teams and the fleets).
	_dip().call("init", st)
	if treaties:
		_dip().call("start_treaties", st)
	# Fog of war (version 8): every faction remembers what it sees at the start.
	_sight().call("update_memory", st)
	return st


## campaign/cdip.gd (it preloads this file: loaded at run time here).
static func _dip() -> GDScript:
	return load("res://campaign/cdip.gd")


## campaign/csight.gd (it preloads this file: loaded at run time here).
static func _sight() -> GDScript:
	return load("res://campaign/csight.gd")


static func _add_building(rs: Dictionary, chain: int, level: int, slots: int) -> void:
	for s in rs["slots"]:
		if int(s[0]) == chain:
			s[1] = maxi(int(s[1]), level)
			return
	if (rs["slots"] as Array).size() < slots:
		(rs["slots"] as Array).append([chain, level])


# ------------------------------------------------------- serialisation ---

static func to_json(st: Dictionary) -> String:
	return JSON.stringify(st, "", true)


## Parse a saved state. Returns {} on failure (bad JSON, wrong format, a
## newer version or a content pack this build does not have); else makes
## its pack the active one (migrate). Numbers come back from JSON as floats: normalise() turns
## every integral float back into an int.
static func from_json(text: String, upto: int = VERSION) -> Dictionary:
	var v = JSON.parse_string(text)
	if not (v is Dictionary):
		return {}
	var st: Dictionary = normalise(v)
	if str(st.get("format", "")) != FORMAT or int(st.get("version", 0)) > VERSION \
			or int(st.get("version", 0)) < MIN_VERSION:
		return {}
	if not CData.has_pack(str(st.get("pack", "rome"))):
		return {}
	return migrate(st, upto)


## Bring a state of an older format up to VERSION (in place; returns it;
## upto 5: only as far as format 5, for tests of the older rules).
## 5 -> 6: the continuous overworld (_migrate6).
## 4 -> 5: free movement: every army gets full points, no destination,
## field stance (army_defaults).
## 3 -> 4: no sieges yet (an empty "sieges" list switches the siege rules on).
## 2 -> 3: every settlement gets an empty builder list "built".
## 7 -> 8: the fog of war (_migrate8).
## 8 -> 9: the breached walls (the version only: the key is absent = 0).
## 9 -> 10: trust, alliances and passage: the arrays of campaign/cdip.gd, all
## zeros (regard_log empty lists); no treaty is applied to a running game.
## 6 -> 7: the teams (_migrate7).
## 1 -> 2: every settlement gets its city_seed (default_city_seed, the same
## value a new campaign gives it, so migrating on two devices agrees).
## Makes the state's content pack the active one first (CData.use_state).
## Online campaigns are not migrated (the server keeps the format a campaign
## was created with): rules read city_seed() which falls back to the same
## default, so a format 1 state plays exactly like its migrated copy.
static func migrate(st: Dictionary, upto: int = VERSION) -> Dictionary:
	CData.use_state(st)
	_migrate_old(st)
	if int(st.get("version", 0)) < 6 and upto >= 6:
		_migrate6(st)
	if int(st.get("version", 0)) < 7 and upto >= 7:
		_migrate7(st)
	if int(st.get("version", 0)) < 8 and upto >= 8:
		_migrate8(st)
	if int(st.get("version", 0)) < 9 and upto >= 9:
		st["version"] = 9  # (8 -> 9: the breached walls; no town has one yet)
	if int(st.get("version", 0)) < 10 and upto >= 10:
		_dip().call("init", st)
		st["version"] = 10
	return st


## 7 -> 8: the fog of war, on; every faction's memory is what it sees now
## (CSight.update_memory: the same on every device).
static func _migrate8(st: Dictionary) -> void:
	st["version"] = 8
	if not st.has("fog"):
		st["fog"] = 1
	_sight().call("update_memory", st)


## 6 -> 7: the teams. All humans on team 0 (they were permanently allied),
## each AI faction on a team of its own, 1.. in index order.
static func _migrate7(st: Dictionary) -> void:
	st["teams"] = default_teams(st.get("humans", []))
	st["version"] = 7


## The teams of a campaign that sets none: the humans (sorted) on team 0,
## each other faction alone on team 1, 2 ... in index order.
static func default_teams(humans: Array) -> Array:
	var out: Array = []
	var next := 1
	for f in nf():
		if humans.has(f):
			out.append(0)
		else:
			out.append(next)
			next += 1
	return out


## Team id of faction f (independents: -1). A state without the key (format
## 6 as built before the teams) reads the default shape.
static func team(st: Dictionary, f: int) -> int:
	if f < 0:
		return -1
	if st.has("teams"):
		return int((st["teams"] as Array)[f])
	return 0 if is_human(st, f) else 1000 + f


static func same_team(st: Dictionary, a: int, b: int) -> bool:
	return a >= 0 and b >= 0 and team(st, a) == team(st, b)


## The factions of team t, in index order.
static func team_members(st: Dictionary, t: int) -> Array:
	var out: Array = []
	for f in nf():
		if team(st, f) == t:
			out.append(f)
	return out


## True if the teams are the default shape (no notices pending): the state
## then hashes as the format 6 state it equals (state_hash).
static func default_shape(st: Dictionary) -> bool:
	return st.has("teams") and not st.has("leaving") and (st["teams"] as Array) == default_teams(st["humans"])


## 5 -> 6: the continuous overworld. Every army stands on a cell: inside the
## walls (stance 1) on its settlement's cell; besiegers and other armies in
## friendly land in the field next to the settlement; armies in hostile land
## without a siege on the region's camp cell, raiding (they were raiding by
## the version 5 rule). A stored march keeps its target: a hostile
## settlement it means to besiege or storm (its cell), else the region's
## field cell. Pending battles get their cell (the settlement's for a
## settlement battle, the camp for a field battle).
static func _migrate6(st: Dictionary) -> void:
	var regions: Array = st.get("regions", [])
	for a in st.get("armies", []):
		var r := int(a["r"])
		var af := int(a["f"])
		var o := int(regions[r]["owner"]) if r >= 0 and r < regions.size() else -1
		var c := field_cell(r)
		var sg := siege_at(st, r)
		var inside := int(a.get("stance", CData.STANCE_FIELD)) == CData.STANCE_GARRISON
		a["stance"] = CData.ST_DEFAULT
		if friendly(st, af, o):
			if inside or not sg.is_empty():
				c = CGrid.site(r)  # inside (besieged armies are inside)
		elif sg.is_empty() and at_war(st, af, o):
			c = CGrid.camp(r)
			if o >= 0:
				a["stance"] = CData.ST_RAID
		place(a, c)
		var d := int(a.get("dest", -1))
		a.erase("dest")
		a["dest_x"] = -1
		a["dest_y"] = -1
		if d >= 0 and d != r:
			var dc := CGrid.site(d) if int(a.get("mode", CData.MODE_MARCH)) != CData.MODE_MARCH else field_cell(d)
			a["dest_x"] = CGrid.cx(dc)
			a["dest_y"] = CGrid.cy(dc)
		if int(a.get("mode", CData.MODE_MARCH)) == CData.MODE_MARCH:
			a["mode"] = CData.MODE_SIEGE
		army_defaults6(a)
		a["mp"] = max_mp6(a)
	for b in st.get("battles", []):
		var r := int(b["r"])
		var c := CGrid.site(r) if int(b.get("settlement", 1)) != 0 else CGrid.camp(r)
		b["x"] = CGrid.cx(c)
		b["y"] = CGrid.cy(c)
	st["version"] = 6


static func _migrate_old(st: Dictionary) -> void:
	if int(st.get("version", 0)) < 2:
		var regions: Array = st.get("regions", [])
		for r in regions.size():
			var rs: Dictionary = regions[r]
			if not rs.has("city_seed"):
				rs["city_seed"] = default_city_seed(r)
		st["version"] = 2
	if int(st.get("version", 0)) < 3:
		# 2 -> 3: builder data; an empty list = everything in the founder's
		# style (exactly what an unmigrated state shows).
		var regions3: Array = st.get("regions", [])
		for r in regions3.size():
			var rs3: Dictionary = regions3[r]
			if not rs3.has("built"):
				rs3["built"] = []
		st["version"] = 3
	if int(st.get("version", 0)) < 4:
		if not st.has("sieges"):
			st["sieges"] = []
		st["version"] = 4
	if int(st.get("version", 0)) < 5:
		for a in st.get("armies", []):
			army_defaults(a)
		st["version"] = 5


## A copy of a NEW campaign as the build of format v (5 or older) made it:
## for tests and AI-only simulations of the older rules (the online
## campaigns of that format play by them). Version 5: no cells (each army
## back on its region, full version 5 points, no destination, march mode,
## field stance); below 5 no free movement keys; below 4 no sieges; below 3
## no builder data.
static func as_format(st_in: Dictionary, v: int) -> Dictionary:
	var c := copy(st_in)
	if v < 6:
		# (Fleets need the overworld: a format 5 Rome state has none, as the build of its day, and no Shipyards.)
		for k in ["fleets", "next_fleet"]:
			c.erase(k)
		if CData.ships_on():
			for rs in c["regions"]:
				var keep: Array = []
				for sl in rs["slots"]:
					if int(sl[0]) != CData.SHIPYARD:
						keep.append(sl)
				rs["slots"] = keep
		for a in c["armies"]:
			for k in ["x", "y", "dest_x", "dest_y", "tgt"]:
				(a as Dictionary).erase(k)
			a["mp"] = max_mp(a)
			a["dest"] = -1
			a["mode"] = CData.MODE_MARCH
			a["stance"] = CData.STANCE_FIELD
			a["idle"] = 0
		for b in c["battles"]:
			for k in ["x", "y", "app"]:
				(b as Dictionary).erase(k)
	if v < 10:
		if _dip().call("undo_start_treaties", c) and v >= 8:
			# (the memory of the start as a build without the treaties saw it: no shared sight)
			for fs in c["factions"]:
				(fs as Dictionary).erase("mem")
			_sight().call("update_memory", c)
		for k in ["repute", "regard", "gift", "passage", "fought", "regard_log", "aleaving", "called", "answered"]:
			c.erase(k)
		(c["settings"] as Dictionary).erase("ai_alliances")
		(c["settings"] as Dictionary).erase("vet")  # (veterancy: version 10 only)
		for b in c["battles"]:
			(b as Dictionary).erase("weather")  # (the battles' weather, 2026-11-09: version 10 only)
		for a in c["armies"]:
			(a as Dictionary).erase("fell")  # (one retreat a turn, 2026-11-12: version 10 only)
	if v < 9:
		for rs in c["regions"]:
			(rs as Dictionary).erase("breach")
	if v < 8:
		c.erase("fog")
		for fs in c["factions"]:
			(fs as Dictionary).erase("mem")
	if v < 7:
		c.erase("teams")
		c.erase("leaving")
	if v < 5:
		for a in c["armies"]:
			for k in ["mp", "dest", "mode", "stance", "idle"]:
				(a as Dictionary).erase(k)
		for b in c["battles"]:
			(b as Dictionary).erase("edge")
	if v < 4:
		c.erase("sieges")
	if v < 3:
		for rs in c["regions"]:
			(rs as Dictionary).erase("built")
	c["version"] = mini(v, VERSION)
	return c


## Free movement keys of a version 5 army (missing ones only): full points,
## no destination, march mode, field stance, not idle.
static func army_defaults(a: Dictionary) -> void:
	if not a.has("mp"):
		a["mp"] = max_mp(a)
	if not a.has("dest"):
		a["dest"] = -1
	if not a.has("mode"):
		a["mode"] = CData.MODE_MARCH
	if not a.has("stance"):
		a["stance"] = CData.STANCE_FIELD
	if not a.has("idle"):
		a["idle"] = 0


## Version 6 keys of an army (missing ones only): no destination or target,
## siege on arrival, default stance, its full points (it must have a cell).
static func army_defaults6(a: Dictionary) -> void:
	var fresh := not a.has("dest_x")
	if fresh:
		a["dest_x"] = -1
		a["dest_y"] = -1
	if not a.has("tgt"):
		a["tgt"] = -1
	if not a.has("mode") or int(a["mode"]) == CData.MODE_MARCH:
		a["mode"] = CData.MODE_SIEGE
	if not a.has("stance"):
		a["stance"] = CData.ST_DEFAULT
	if not a.has("idle"):
		a["idle"] = 0
	a.erase("dest")
	if not a.has("x"):
		place(a, field_cell(int(a["r"])))
	if fresh or not a.has("mp"):
		a["mp"] = max_mp6(a)


## The continuous overworld applies (state version 6 and later): armies on
## the nav grid (campaign/cgrid.gd), paths of cells, zones of control,
## contact battles, sieges by moving onto a settlement, support by radius,
## stances. Older states keep their own rules exactly (an unmigrated online
## campaign of format 5 keeps region hops).
static func grid_on(st: Dictionary) -> bool:
	return int(st.get("version", 0)) >= 6


## Army a's cell (version 6).
static func cell(a: Dictionary) -> int:
	return int(a["y"]) * CGrid.width() + int(a["x"])


## Put army a on cell c (and its cached region).
static func place(a: Dictionary, c: int) -> void:
	a["x"] = CGrid.cx(c)
	a["y"] = CGrid.cy(c)
	var r := CGrid.region(c)
	if r >= 0:
		a["r"] = r


## Where an army of region r stands in the field: the first cell of the
## region next to the settlement (neighbour order N, NE ... NW), else the
## settlement's cell.
static func field_cell(r: int) -> int:
	var s := CGrid.site(r)
	for k in 8:
		var c := CGrid.at(CGrid.cx(s) + CGrid.DX[k], CGrid.cy(s) + CGrid.DY[k])
		if c >= 0 and CGrid.region(c) == r and CGrid.step_cost(s, c) > 0:
			return c
	return s


## The k-th field cell next to settlement r (k wraps over the free ones).
static func ring_cell(r: int, k: int) -> int:
	var s := CGrid.site(r)
	var list: Array[int] = []
	for d in 8:
		var c := CGrid.at(CGrid.cx(s) + CGrid.DX[d], CGrid.cy(s) + CGrid.DY[d])
		if c >= 0 and CGrid.passable(c) and CGrid.step_cost(s, c) > 0:
			list.append(c)
	if list.is_empty():
		return s
	return list[posmod(k, list.size())]


## Movement points a turn of army a in a version 6 state: by its slowest arm
## (MP6_*), then its stance (forced march more, raiding less).
static func max_mp6(a: Dictionary) -> int:
	var base := CData.MP6_FOOT
	var v5 := max_mp(a)
	if v5 == CData.MP_CAV:
		base = CData.MP6_CAV
	elif v5 == CData.MP_ART:
		base = CData.MP6_ART
	match int(a.get("stance", CData.ST_DEFAULT)):
		CData.ST_FORCED:
			base = base * CData.FORCED_MP_PCT / 100
		CData.ST_RAID:
			base = base * CData.RAID_MP_PCT / 100
		CData.ST_FORTIFY:
			base = 0
	return base


## Full points a turn of army a in state st (by the state's format).
static func full_mp(st: Dictionary, a: Dictionary) -> int:
	return max_mp6(a) if grid_on(st) else max_mp(a)


## Free movement rules apply (state version 5 and later). An unmigrated
## online campaign of format 1-4 keeps one region a turn, entering hostile
## land lays siege or attacks, and land-adjacent reinforcement.
static func moves_on(st: Dictionary) -> bool:
	return int(st.get("version", 0)) >= 5


## Movement points a turn of army a (its slowest arm): riders only (any
## row on a horse or a camel: cavalry, light horse, camel archers) MP_CAV,
## any artillery MP_ART (not batteries whose crews carry them: "carried"), else MP_FOOT.
static func max_mp(a: Dictionary) -> int:
	var all_cav := true
	var units: Array = a.get("units", [])
	for u in units:
		var ty := unit_type(u)
		var c := UT.cls(ty)
		if c == UT.CLS_ART and UT.stat(ty, "carried") == 0:
			return CData.MP_ART  # (scorpions' crews carry them: the foot's pace)
		var mount := UT.stat(ty, "mount")
		var rider := mount == UT.MOUNT_HORSE or mount == UT.MOUNT_CAMEL
		if CData.old_mp:
			rider = c == UT.CLS_CAV and mount != UT.MOUNT_ELEPHANT  # (test switch: before 2026-10-09)
		if not rider:
			all_cav = false  # (foot, and elephants, march at the foot's pace)
	return CData.MP_CAV if all_cav and not units.is_empty() else CData.MP_FOOT


## Points army a has left this turn.
static func mp(a: Dictionary) -> int:
	return int(a.get("mp", max_mp(a)))


static func stance(a: Dictionary) -> int:
	return int(a.get("stance", CData.STANCE_FIELD))


## Note that chain `chain` (-1: the settlement itself) reached `level` in
## region r, built by its owner now (independent: the founder's culture).
## Only states of format 3 keep this (an unmigrated online format 1-2 state
## never gains the key, so every client on it computes the same state).
static func record_built(st: Dictionary, r: int, chain: int, level: int) -> void:
	var rs: Dictionary = st["regions"][r]
	if not rs.has("built"):
		return
	(rs["built"] as Array).append([chain, level, owner_culture(st, r)])


## Culture of region r's owner (independent: the founder's).
static func owner_culture(st: Dictionary, r: int) -> int:
	var o := owner(st, r)
	return CData.faction_culture(o) if o >= 0 else CData.region_culture(r)


## Culture that built level `level` of chain `chain` (-1: the settlement
## level) in region r: the last matching builder entry, else the founder.
static func builder_culture(st: Dictionary, r: int, chain: int, level: int) -> int:
	var rs: Dictionary = st["regions"][r]
	var out := CData.region_culture(r)
	var b: Array = rs.get("built", [])
	for e in b:
		if int(e[0]) == chain and int(e[1]) == level:
			out = int(e[2])
	return out


## The battle map seed a settlement is given when its campaign starts
## (derived from the region index only: every campaign has the same Roma).
static func default_city_seed(r: int) -> int:
	var h := (r + 1) * 2654435761 + 0x5CA1AB1E
	h = (h ^ (h >> 15)) * 0x2C1B3C6D
	return (h ^ (h >> 12)) & 0x7FFFFFFF


## Settlement r's battle map seed (stored, or the default for a format 1
## state, which is the same number).
static func city_seed(st: Dictionary, r: int) -> int:
	var rs: Dictionary = st["regions"][r]
	return int(rs.get("city_seed", default_city_seed(r)))


## Deep copy with floats turned into ints (JSON numbers) and bools into 0/1.
static func normalise(v):
	if v is float:
		return int(v)
	if v is bool:
		return 1 if v else 0
	if v is Array:
		var out: Array = []
		for x in v:
			out.append(normalise(x))
		return out
	if v is Dictionary:
		var out := {}
		for k in v:
			out[str(k)] = normalise(v[k])
		return out
	return v


## 32-bit hash of the whole state (MD5 of the canonical JSON: keys sorted).
static func state_hash(st: Dictionary) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	var view := st
	if int(st.get("version", 0)) == 7 and default_shape(st):
		# The default teams are what format 6 always was: hash that state,
		# so a campaign that uses no teams keeps its hash.
		view = st.duplicate()
		view.erase("teams")
		view["version"] = 6
	ctx.update(to_json(view).to_utf8_buffer())
	return ctx.finish().decode_u32(0)


static func hash_text(st: Dictionary) -> String:
	return "%08x" % state_hash(st)


static func copy(st: Dictionary) -> Dictionary:
	return st.duplicate(true)


# ------------------------------------------------------------------ rng ---

## Uniform integer in 0..n-1 from the state's RNG (advances it).
static func rand(st: Dictionary, n: int) -> int:
	var x: int = int(st["rng"])
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	x &= 0xFFFFFFFF
	if x == 0:
		x = 0x5EED
	st["rng"] = x
	return x % maxi(n, 1)


# -------------------------------------------------------------- queries ---

static func nf() -> int:
	return CData.faction_count()


static func dip(st: Dictionary, a: int, b: int) -> int:
	if a == b:
		return ALLIED
	if a < 0 or b < 0:
		return WAR  # independents can always be attacked (they never act)
	return int(st["dip"][a * nf() + b])


static func set_dip(st: Dictionary, a: int, b: int, v: int) -> void:
	var n := nf()
	st["dip"][a * n + b] = v
	st["dip"][b * n + a] = v
	st["dip_turn"][a * n + b] = int(st.get("turn", 0))
	st["dip_turn"][b * n + a] = int(st.get("turn", 0))


static func dip_since(st: Dictionary, a: int, b: int) -> int:
	return int(st["turn"]) - int(st["dip_turn"][a * nf() + b])


static func at_war(st: Dictionary, a: int, b: int) -> bool:
	if a == b or (a < 0 and b < 0):
		return false
	return dip(st, a, b) == WAR and not same_team(st, a, b)


## Same side: the same faction, the same team, or allied (the dip matrix).
static func friendly(st: Dictionary, a: int, b: int) -> bool:
	if a < 0 or b < 0:
		return a == b
	return a == b or team(st, a) == team(st, b) or dip(st, a, b) == ALLIED


static func is_human(st: Dictionary, f: int) -> bool:
	return f >= 0 and (st["humans"] as Array).has(f)


static func alive(st: Dictionary, f: int) -> bool:
	return f >= 0 and int(st["factions"][f]["alive"]) != 0


static func owner(st: Dictionary, r: int) -> int:
	return int(st["regions"][r]["owner"])


static func army_index(st: Dictionary, id: int) -> int:
	var arr: Array = st["armies"]
	for i in arr.size():
		if int(arr[i]["id"]) == id:
			return i
	return -1


static func army(st: Dictionary, id: int) -> Dictionary:
	var i := army_index(st, id)
	return st["armies"][i] if i >= 0 else {}


## An army aboard a fleet (a pack with ships: it leaves "armies" while at
## sea; campaign/cfleet.gd), {} none.
static func carried_army(st: Dictionary, id: int) -> Dictionary:
	for fl in st.get("fleets", []):
		for a in fl["carry"]:
			if int(a["id"]) == id:
				return a
	return {}


static func armies_in(st: Dictionary, r: int) -> Array:
	var out: Array = []
	for a in st["armies"]:
		if int(a["r"]) == r:
			out.append(a)
	return out


static func armies_of(st: Dictionary, f: int) -> Array:
	var out: Array = []
	for a in st["armies"]:
		if int(a["f"]) == f:
			out.append(a)
	return out


static func regions_of(st: Dictionary, f: int) -> Array[int]:
	var out: Array[int] = []
	for r in CData.region_count():
		if owner(st, r) == f:
			out.append(r)
	return out


static func battle_at(st: Dictionary, r: int) -> Dictionary:
	for b in st["battles"]:
		if int(b["r"]) == r and not b.has("sea"):  # (a sea battle off r is not in it)
			return b
	return {}


## Siege rules apply (state version 4 and later: the state has "sieges").
## An unmigrated online campaign of format 1-3 has no sieges: every move
## into a hostile region assaults at once, exactly as those builds did.
static func sieges_on(st: Dictionary) -> bool:
	return st.has("sieges")


## The siege of region r ({} if none).
static func siege_at(st: Dictionary, r: int) -> Dictionary:
	if not st.has("sieges"):
		return {}
	for sg in st["sieges"]:
		if int(sg["r"]) == r:
			return sg
	return {}


## Turns of supplies a settlement holds when a siege starts: SIEGE_SUPPLY by
## level, +1 with granaries (farms at SIEGE_GRANARY_FARM or more), + the walls
## level (CData.TEETH_STARVE).
static func siege_supply(st: Dictionary, r: int) -> int:
	var s := int(CData.SIEGE_SUPPLY[int(st["regions"][r]["level"])])
	if CData.TEETH_STARVE != 0:
		s += walls(st, r)
	if building(st, r, CData.FARM) >= CData.SIEGE_GRANARY_FARM:
		s += 1
	return s


static func battle(st: Dictionary, id: int) -> Dictionary:
	for b in st["battles"]:
		if int(b["id"]) == id:
			return b
	return {}


static func unit_type(u: Dictionary) -> int:
	return UT.index_of(str(u["t"]))


static func unit_count(a: Dictionary) -> int:
	return (a["units"] as Array).size()


static func men(a: Dictionary) -> int:
	var n := 0
	for u in a["units"]:
		n += int(u["n"])
	return n


## Level of building chain c in region r (0 = none).
static func building(st: Dictionary, r: int, c: int) -> int:
	for s in st["regions"][r]["slots"]:
		if int(s[0]) == c:
			return int(s[1])
	return 0


static func slot_count(r: int, level: int) -> int:
	return int(CData.SLOTS[level]) + (CData.CAPITAL_SLOTS if CData.is_capital(r) else 0)


static func walls(st: Dictionary, r: int) -> int:
	return building(st, r, CData.WALLS)


## Wall stretches of settlement r still breached from a battle (version 9; docs/design/campaign_rules.md
## "Breached walls on the campaign (as built)"): the region's "breach", absent = 0.
static func breach(st: Dictionary, r: int) -> int:
	return int(st["regions"][r].get("breach", 0))


## Unit type key for line at tier for faction f ("" if not in its roster).
static func roster_type(f: int, line: String, tier: int) -> String:
	var ro: Dictionary = CData.roster(f)
	if not ro.has(line):
		return ""
	var tiers: Array = ro[line]
	if tier < 1 or tier > tiers.size():
		return ""
	return str(tiers[tier - 1])


## Unit upkeep per turn (a unit costs its full upkeep whatever its strength).
static func upkeep_of(ty: int) -> int:
	return UT.price_of(ty) * CData.UPKEEP_PCT / 100 * UT.stat(ty, "upkeep_pct") / 100


## Veterancy (2026-11-06; docs/design/campaign_rules.md "Veterancy and Retrain"): the experience a unit needs
## for each level (Blooded, Seasoned, Hardened) and the strength each level adds (%, the formula and the AI's
## odds: CRules.vet_*). VET_STR_PCT was planned at 5; the refit (tests/campaign_battles.gd --only=fit, its
## veterancy cell: Hardened attackers fought 52.1 % at equal men, the formula 59.0 % at +15 %) set it at 4.
const VET_XP: Array[int] = [0, 250, 600, 1000]  # (planned 300 / 700 / 1,200; the tuning round of 2026-11-06)
const VET_STR_PCT := 4


## Unit entry u's veterancy level (0-3) from its "xp" (absent 0).
static func vet_level(u: Dictionary) -> int:
	var xp := int(u.get("xp", 0))
	for lv in range(3, 0, -1):
		if xp >= VET_XP[lv]:
			return lv
	return 0


## Military strength of an army (men weighted by price per man; the AI and
## the battle formula use it). A levelled unit counts VET_STR_PCT % more a level.
static func strength(a: Dictionary) -> int:
	var s := 0
	var mis := 0
	var bonus := 0
	var cmd := 0
	for u in a["units"]:
		var ty := unit_type(u)
		var v := int(u["n"]) * UT.price_of(ty) / maxi(UT.size_of(ty), 1) * UT.stat(ty, "str_pct") / 100
		if u.has("xp"):
			v = v * (100 + VET_STR_PCT * vet_level(u)) / 100
		s += v
		var c := UT.cls(ty)
		if c == UT.CLS_MISSILE or c == UT.CLS_ART:
			mis += v
		var w := UT.stat(ty, "wagon")
		if w >= 0 and int(u["n"]) > 0:
			bonus = maxi(bonus, UT.wagon_stat(w, "bonus_pct"))
		if int(u["n"]) > 0:
			cmd = maxi(cmd, UT.stat(ty, "cmd_pct"))
	# An ammunition wagon keeps the missile troops and engines shooting
	# (the best wagon of the army: UnitTypes.WAGONS bonus_pct). A general
	# (cmd_pct, the best of the army) adds to the whole.
	s += mis * bonus / 100
	if cmd > 0:
		s = s * (100 + cmd) / 100
	return s


## Units of army a whose row carries a command aura (the general).
static func generals(a: Dictionary) -> int:
	var n := 0
	for u in a["units"]:
		if is_general(str(u["t"])):
			n += 1
	return n


## Unit type `key` is a general (its row has a command aura).
static func is_general(key: String) -> bool:
	var ty := UT.index_of(key)
	return ty >= 0 and UT.stat(ty, "cmd_r") > 0
