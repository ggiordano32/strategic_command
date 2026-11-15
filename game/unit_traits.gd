extends RefCounted
## What a unit type is good at, in glyphs. View-side only: everything here is
## derived from the unit type rows (sim/unit_types.gd), so a new row gets its
## traits, class counters and pips for free; nothing is written back to the
## sim. Used by the unit cards (recruit lists, army cards, pre-battle card),
## the unit book and the battle matchup mark.
##
## TRAITS (traits(ty), at most 3, in this priority; the text is the tap hint):
##   siege       CLS_ART (engines of any kind)
##   shock       charge >= 60 (cavalry, generals, elephants)
##   anti_cav    brace > 0 or vs_cav > 0 (spears, pikes), or a horse scare
##               (scare_r > 0 with no armour limit: camels)
##   fearsome    fear_r > 0 (elephants) or an armour-limited scare (dogs)
##   ap          m_ap >= 50 (javelins, bolts, elephants' crews)
##   long_range  m_range >= 140 m, or any engine
##   skirmish    skirm == 1
##   fire        (only when a faction is given) it can carry a fire kind that
##               the faction fields (CData.AMMO_AVAIL)
##   beast       mount is a camel, elephant or dog (2, 3, 4)
##   fast        run >= 420, or mounted and not shock
## CLASSES (the six enemy classes, CLASS_NAMES order: foot, spear, horse,
## missile, beast, engine). own_class(ty) is what a unit counts as when it is
## the target: engine (CLS_ART), beast (mount 2-4), horse (mount 1), missile
## (CLS_MISSILE), spear (brace > 0: spears and pikes), else foot.
## classes_good / classes_bad come from the unit's shape, read off the stats of
## its base type (tiers of one line share their counters; a handler unit takes
## its dogs'):
##   engine battery   good: foot, spear, engine;  bad: horse, beast, missile
##   mounted shock    good: foot, missile, engine; bad: spear, beast
##     (a horse scare adds good: horse and drops nothing)
##   elephant         good: foot, horse;           bad: missile
##   camel (melee)    good: horse, missile;        bad: spear, foot
##   pack (dogs)      good: missile, engine;       bad: spear, foot, beast
##   missile on foot  good: foot; + spear if m_ap >= 25 and range >= 140 m;
##                    + missile if skirmishing or m_ap < 25; + beast if
##                    m_ap >= 25 and (range >= 140 m or m_ap >= 50); + engine
##                    (crews) if skirmishing; bad: horse (it reaches them),
##                    + spear if skirmishing or m_ap < 25
##   missile mounted  good: foot, engine (+ horse if it scares); bad: horse
##     (the scare removes it), spear, + beast when it has no scare
##   pike             good: foot, spear, horse;    bad: missile, engine
##   spear            good: horse, beast;          bad: missile
##   heavy foot (armour >= 14 at base): good: foot, missile; bad: spear
##   light foot       good: missile, engine;       bad: horse, spear
##   support (wagon)  good: none;                  bad: foot, horse
## PIPS (pips(ty): attack, defence, armour, missile, speed, 0-4): the stat
## over the best of its class (CLS_*) for attack / defence / armour (engines:
## shot energy for attack), the missile rating (damage x (100 + ap) / reload,
## blast and pierce ignored) over the best of all missile rows (engines are
## scaled among engines: their energy is another scale), run over the best run
## of every row. A non-zero stat is at least 1 pip. Each setting (UT.pack_of)
## is measured among its own rows (the West's guns do not shrink Rome's pips).

const UT := preload("res://sim/unit_types.gd")
const CData := preload("res://campaign/cdata.gd")

const CLASS_NAMES: Array[String] = ["foot", "spear", "horse", "missile", "beast", "engine"]
const CLASS_LABEL: Array[String] = ["Foot", "Spears", "Horse", "Missile", "Beasts", "Engines"]
const CLASS_ICONS: Array[String] = ["cl_foot", "cl_spear", "cl_horse", "cl_missile", "cl_beast", "cl_engine"]
const FOOT := 0
const SPEAR := 1
const HORSE := 2
const MISSILE := 3
const BEAST := 4
const ENGINE := 5

## Recruit list groups, in order: the six classes by own class, then support.
const GROUP_LABEL: Array[String] = ["Foot", "Spears", "Missile", "Horse", "Beasts", "Engines", "Support"]
const GROUP_ICONS: Array[String] = ["cl_foot", "cl_spear", "cl_missile", "cl_horse", "cl_beast", "cl_engine", "men"]

const TRAIT_ORDER: Array[String] = ["siege", "siege_foot", "shock", "anti_cav", "fearsome", "ap", "long_range", "skirmish", "fire", "beast", "fast"]
const TRAIT_TEXT := {
	"siege_foot": "Siege specialists: grenades break gates and clear walls and houses; weak in the open field.",
	"siege": "Siege engine: batters and shoots from set-up positions; crews are fragile.",
	"shock": "Shock: a charge knocks soldiers down; needs a run-up.",
	"anti_cav": "Anti-cavalry: braces against charges or scares horses.",
	"fearsome": "Fearsome: enemies near it lose morale.",
	"ap": "Armour piercing: its missiles bite through armour.",
	"long_range": "Long range: 140 m or more.",
	"skirmish": "Skirmisher: shoots and keeps its distance.",
	"fire": "Fire: can carry fire ammunition for this faction.",
	"beast": "Beast: camels, elephants and dogs have their own rules.",
	"fast": "Fast: runs and manoeuvres quickly.",
}
const TRAIT_ICONS := {
	"siege": "tr_siege", "siege_foot": "tr_siege", "shock": "tr_shock", "anti_cav": "tr_anti_cav", "fearsome": "tr_fearsome", "ap": "tr_ap",
	"long_range": "tr_long_range", "skirmish": "tr_skirmish", "fire": "tr_fire", "beast": "tr_beast", "fast": "tr_fast",
}
const CLASS_TEXT: Array[String] = ["foot soldiers", "spears and pikes", "horsemen", "missile troops", "camels, elephants and dogs", "artillery and engines"]
const PIP_NAMES: Array[String] = ["attack", "defence", "armour", "missile", "speed"]
const M := 1024


static func traits(ty: int, faction: int = -1) -> Array[String]:
	var have := {}
	var cl := UT.cls(ty)
	var mount := UT.stat(ty, "mount")
	var shock := UT.stat(ty, "charge") >= 60
	have["siege"] = cl == UT.CLS_ART
	have["siege_foot"] = UT.key_of(ty) == "grenadiers"  # (2026-11-13: the grenadiers are the siege specialists)
	have["shock"] = shock
	have["anti_cav"] = UT.stat(ty, "brace") > 0 or UT.stat(ty, "vs_cav") > 0 \
		or (UT.stat(ty, "scare_r") > 0 and UT.stat(ty, "scare_am") < 0)
	have["fearsome"] = UT.stat(ty, "fear_r") > 0 or (UT.stat(ty, "scare_r") > 0 and UT.stat(ty, "scare_am") >= 0)
	have["ap"] = UT.stat(ty, "m_ap") >= 50 and UT.stat(ty, "m_ammo") > 0
	have["long_range"] = UT.stat(ty, "m_range") >= 140 * M or (cl == UT.CLS_ART and UT.stat(ty, "m_ammo") > 0)
	have["skirmish"] = UT.stat(ty, "skirm") == 1
	have["fire"] = faction >= 0 and has_fire(ty, faction)
	have["beast"] = mount >= 2
	have["fast"] = UT.stat(ty, "run") >= 420 or (mount == 1 and not shock)
	var out: Array[String] = []
	for t in TRAIT_ORDER:
		if have[t] and out.size() < 3:
			out.append(t)
	return out


## True if unit type ty can carry a fire ammunition kind that faction (index)
## fields (CData.AMMO_AVAIL).
static func has_fire(ty: int, faction: int) -> bool:
	var fk: String = str(CData.FACTIONS[faction]["key"]) if faction >= 0 and faction < CData.FACTIONS.size() else ""
	for k in UT.ammo_specials(ty):
		if UT.ammo_stat(k, "fire") <= 0:
			continue
		for row in CData.AMMO_AVAIL:
			if str(row[0]) == str(UT.AMMO[k]["key"]) and (row[1] as Array).has(fk):
				return true
	return false


## The mark of a unit that carries a special ammunition kind (its "ak", a UT.AMMO row): glyph, the adjective after its
## name ("Bowmen - poisoned") and the words the long press says. Per unit, not per type: a plain Bowmen has none.
const AMMO_ICONS := {
	"poison_arrows": "am_poison", "fire_arrows": "am_fire", "fire_javelins": "am_fire", "heavy_bolts": "am_heavy",
	"lead_bullets": "am_lead", "fire_pots": "am_pots", "explosive": "am_blast",
}
const AMMO_ADJ := {
	"poison_arrows": "poisoned", "fire_arrows": "fire arrows", "fire_javelins": "fire javelins", "heavy_bolts": "heavy bolts",
	"lead_bullets": "lead shot", "fire_pots": "fire pots", "explosive": "explosive",
}
## The mark's colour: poison green, flame orange, the rest brass.
static func ammo_color(k: int) -> Color:
	var key := str(UT.AMMO[k]["key"]) if k >= 0 and k < UT.AMMO.size() else ""
	if key == "poison_arrows":
		return Color(0.55, 0.9, 0.3)
	if UT.ammo_stat(k, "fire") > 0:
		return Color(1.0, 0.62, 0.25)
	return Color(0.95, 0.82, 0.45)


static func ammo_icon(k: int) -> String:
	if k < 0 or k >= UT.AMMO.size():
		return ""
	return str(AMMO_ICONS.get(str(UT.AMMO[k]["key"]), "ammo"))


static func ammo_adj(k: int) -> String:
	if k < 0 or k >= UT.AMMO.size():
		return ""
	return str(AMMO_ADJ.get(str(UT.AMMO[k]["key"]), UT.ammo_text(k, "short")))


## Veterancy (2026-11-06; docs/design/ui.md "Veterancy marks and Retrain"): the level names (the sim's VET_*, the
## campaign's CRules.VET_NAMES) and the experience each needs (CState.VET_XP).
const VET_NAMES: Array[String] = ["Fresh", "Blooded", "Seasoned", "Hardened"]
const VET_XP: Array[int] = [0, 250, 600, 1000]
const VET_DOES := "Lands more blows, blocks more with its shield, reloads faster, shoots straighter, holds longer and rallies sooner."


## A campaign unit entry's level from its "xp" (0-3).
static func vet_of(u: Dictionary) -> int:
	var xp := int(u.get("xp", 0))
	for lv in range(3, 0, -1):
		if xp >= VET_XP[lv]:
			return lv
	return 0


## The card's tip line: "Seasoned: 2 stars, 11 battles" ("" fresh and never fought).
static func vet_short(u: Dictionary) -> String:
	var lv := vet_of(u)
	var nb := int(u.get("xb", 0))
	if lv == 0 and nb == 0:
		return ""
	if lv == 0:
		return "Fresh: %d battle%s" % [nb, "" if nb == 1 else "s"]
	return "%s: %d star%s, %d battle%s" % [VET_NAMES[lv], lv, "" if lv == 1 else "s", nb, "" if nb == 1 else "s"]


## The unit page's lines: "Seasoned (2 stars): 9 battles, 140 kills. Lands more blows ... Next: Hardened at 1,000 XP
## (now 840)."
static func vet_text(u: Dictionary) -> String:
	var lv := vet_of(u)
	var xp := int(u.get("xp", 0))
	var t := "%s%s: %d battles, %d kills." % [VET_NAMES[lv], " (%d star%s)" % [lv, "" if lv == 1 else "s"] if lv > 0 else "",
		int(u.get("xb", 0)), int(u.get("xk", 0))]
	if lv > 0:
		t += " " + VET_DOES
	if lv < 3:
		t += " Next: %s at %s XP (now %s)." % [VET_NAMES[lv + 1], _thousands(VET_XP[lv + 1]), _thousands(xp)]
	return t


## A battle's level change for the report and the result screen: v is a battle event's "vet" row [faction, army, unit
## key, nth of its type, level, was], name the unit's display name: "The 2nd Musketeers earned a star: now Seasoned."
static func vet_change_text(v: Array, name: String) -> String:
	var nm := "The %s %s" % [ordinal(int(v[3])), name]
	var lv := int(v[4])
	if lv > int(v[5]):
		return "%s earned a star: now %s." % [nm, VET_NAMES[lv]]
	if lv > 0:
		return "%s were cut to pieces and are %s again." % [nm, VET_NAMES[lv]]
	return "%s were cut to pieces and lost their star." % nm


## "1st", "2nd", "3rd", "4th" ...
static func ordinal(n: int) -> String:
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		suf = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suf]


static func _thousands(n: int) -> String:
	return str(n) if n < 1000 else "%d,%03d" % [n / 1000, n % 1000]


## What the carried kind does, for a long press: "Carries poisoned arrows (...)".
static func ammo_mark_text(k: int) -> String:
	if k < 0 or k >= UT.AMMO.size():
		return ""
	return "Carries %s (%d%% of the load, %d%% damage, %d%% range%s): %s" % [UT.ammo_text(k, "name").to_lower(),
		UT.ammo_stat(k, "share"), UT.ammo_stat(k, "dmg"), UT.ammo_stat(k, "range"),
		", sets things alight" if UT.ammo_stat(k, "fire") > 0 else (", poisons" if UT.ammo_stat(k, "poison") > 0 else ""),
		UT.ammo_text(k, "desc")]


static func trait_text(t: String) -> String:
	return str(TRAIT_TEXT.get(t, t))


## Hand to hand, one plain line for the unit book (the row's melee doctrine: mel_kind, mel_front,
## fb_kind, fb_pct, edge_pct, arm_out; docs/design/battle_sim.md "Unit melee doctrine"). "" for a row
## that does not fight (a ship, the diplomat, the missionary).
const MEL_FRONT_TEXT := {
	"sword": "sword and shield", "short_sword": "short swords", "spear": "the spear", "pike": "the pike",
	"bayonet": "a plug bayonet on the musket", "cutlass": "the cutlass", "hanger": "the hanger (a short sword), muskets slung",
	"clubbed_musket": "clubbed muskets", "club": "the club", "axe": "the axe", "machete": "the machete", "knife": "knives",
	"javelin": "a javelin kept in hand, then a short sword", "lance": "the lance at the charge, then the sword", "tusks": "tusks and weight",
	"bite": "teeth", "staff": "a staff", "none": ""}
const FB_TEXT := {"short_sword": "a short sword", "sword": "the sword"}


static func melee_text(ty: int) -> String:
	var front := UT.text(ty, "mel_front")
	var kind := UT.text(ty, "mel_kind")
	if front == "none" or kind == "none":
		return ""
	var ft := str(MEL_FRONT_TEXT.get(front, front))
	if front == "sword" and UT.stat(ty, "mount") != UT.MOUNT_FOOT:
		ft = "the sword" if UT.stat(ty, "pistols") == 0 else "pistols at contact, then the sword"
	var s := "Hand to hand: " + ft
	if front == "clubbed_musket":
		s += ", no bayonet"
	if front == "bayonet":
		s += " in the front rank (a game reading: bayonets came into use later in the century)"
	elif front == "cutlass" and kind == "shot":
		s = "Hand to hand: the front rank slings the musket and draws the cutlass at contact"
	if UT.stat(ty, "pistols") > 0 and UT.stat(ty, "mount") == UT.MOUNT_FOOT:
		s += ("; a pistol shot at contact first" if UT.stat(ty, "pistols") == 1 else "; a brace of pistols at contact first")
	if kind == "close" and UT.stat(ty, "m_ammo") > 0 and UT.stat(ty, "grenades") == 0 and UT.stat(ty, "m_ak") != UT.ammo_index("grenade"):
		s = "Hand to hand: close fighters: they go in at the run throwing, never stand off, then " + ft
	if UT.stat(ty, "arm_out") != 0:
		var fb := str(FB_TEXT.get(UT.text(ty, "fb_kind"), UT.text(ty, "fb_kind")))
		if UT.cls(ty) == UT.CLS_PIKE:
			s += ". Caught at close quarters from the flank or rear, or out of order, the man in contact drops it for %s, much worse; the ranks behind keep the pike" % fb
		else:
			s += ". Out of order (disordered or wavering) at close quarters: %s (about %d %%)" % [fb, UT.stat(ty, "fb_pct")]
		if UT.stat(ty, "arm_turn") > 0:
			s += "; a block not held in front turns about, slowly"
	if UT.stat(ty, "edge_pct") > 0 and kind == "sword":
		s += ". Gets inside a pike block's points from its flank or rear (+%d to hit and to parry there)" % UT.stat(ty, "edge_pct")
	elif UT.stat(ty, "edge_pct") > 0:
		s += ". From woods, an edge (+%d to hit) on a unit out of order" % UT.stat(ty, "edge_pct")
	return s + "."


## What the unit counts as when it is the target.
static func own_class(ty: int) -> int:
	var cl := UT.cls(ty)
	var mount := UT.stat(ty, "mount")
	if cl == UT.CLS_ART:
		return ENGINE
	if mount >= 2:
		return BEAST
	if mount == 1:
		return HORSE
	if cl == UT.CLS_MISSILE:
		return MISSILE
	if cl == UT.CLS_PIKE or UT.stat(ty, "brace") > 0:
		return SPEAR
	return FOOT


## The recruit-list group (index into GROUP_LABEL): the unit's own class
## (missile cavalry with the horse), wagons as support, the dog handlers with
## the beasts.
static func group_of(ty: int) -> int:
	if UT.stat(ty, "wagon") >= 0:
		return 6
	if UT.stat(ty, "pack_n") > 0:
		return 4
	return [0, 1, 3, 2, 4, 5][own_class(ty)]


static func classes_good(ty: int) -> Array[int]:
	return _counters(ty)[0]


static func classes_bad(ty: int) -> Array[int]:
	return _counters(ty)[1]


## [good, bad] class index arrays (ascending), see the head comment.
static func _counters(ty: int) -> Array:
	var good := {}
	var bad := {}
	var pk := UT.stat(ty, "pack_type")
	if UT.stat(ty, "pack_n") > 0 and pk >= 0:
		return _counters(pk)
	if UT.stat(ty, "wagon") >= 0:
		bad = {FOOT: 1, HORSE: 1}
		return [_sorted(good), _sorted(bad)]
	var b := UT.base_of(ty)
	var cl := UT.cls(b)
	var mount := UT.stat(b, "mount")
	var ap := UT.stat(b, "m_ap")
	var rng := UT.stat(b, "m_range")
	var shooter := UT.stat(b, "m_ammo") > 0 and rng > 0
	var skirm := UT.stat(b, "skirm") == 1
	var scares := UT.stat(b, "scare_r") > 0 and UT.stat(b, "scare_am") < 0
	if cl == UT.CLS_ART:
		good = {FOOT: 1, SPEAR: 1, ENGINE: 1}
		bad = {HORSE: 1, BEAST: 1, MISSILE: 1}
	elif mount == 3:
		good = {FOOT: 1, HORSE: 1}
		bad = {MISSILE: 1}
	elif mount == 4:
		good = {MISSILE: 1, ENGINE: 1}
		bad = {SPEAR: 1, FOOT: 1, BEAST: 1}
	elif mount == 2 and not shooter:
		good = {HORSE: 1, MISSILE: 1}
		bad = {SPEAR: 1, FOOT: 1}
	elif mount >= 1 and shooter:
		good = {FOOT: 1, ENGINE: 1}
		bad = {SPEAR: 1}
		if scares:
			good[HORSE] = 1
		else:
			bad[HORSE] = 1
		if mount == 1:
			bad[BEAST] = 1
	elif mount == 1:
		good = {FOOT: 1, MISSILE: 1, ENGINE: 1}
		bad = {SPEAR: 1, BEAST: 1}
	elif shooter:
		good[FOOT] = 1
		bad[HORSE] = 1
		if ap >= 25 and rng >= 140 * M:
			good[SPEAR] = 1
		if ap >= 25 and (rng >= 140 * M or ap >= 50):
			good[BEAST] = 1
		if skirm or ap < 25:
			good[MISSILE] = 1
			bad[SPEAR] = 1
		if skirm:
			good[ENGINE] = 1
	elif cl == UT.CLS_PIKE:
		good = {FOOT: 1, SPEAR: 1, HORSE: 1}
		bad = {MISSILE: 1, ENGINE: 1}
	elif UT.stat(b, "brace") > 0:
		good = {HORSE: 1, BEAST: 1}
		bad = {MISSILE: 1}
	elif UT.stat(b, "armour") >= 14:
		good = {FOOT: 1, MISSILE: 1}
		bad = {SPEAR: 1}
	else:
		good = {MISSILE: 1, ENGINE: 1}
		bad = {HORSE: 1, SPEAR: 1}
	for k in good.keys():
		bad.erase(k)
	return [_sorted(good), _sorted(bad)]


static func _sorted(d: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for c in 6:
		if d.has(c):
			out.append(c)
	return out


## Matchup of attacker a against defender d: 1 up (the attacker's strengths
## meet the defender's class), -1 down, 0 level. For the battle HUD.
static func matchup(a: int, d: int) -> int:
	var c := own_class(d)
	var up := classes_good(a).has(c)
	var down := classes_bad(a).has(c)
	if up == down:
		return 0
	return 1 if up else -1


# ------------------------------------------------------------------ pips ---

static var _max := {}


## The five pips, 0-4 each.
static func pips(ty: int) -> Dictionary:
	_prep()
	var cl := UT.cls(ty)
	var art := cl == UT.CLS_ART
	var pk := UT.pack_of(ty)
	var out := {}
	out["attack"] = _pip(UT.stat(ty, "m_damage") if art else UT.stat(ty, "attack"), _max[pk + "a%d" % cl])
	out["defence"] = _pip(UT.stat(ty, "defence"), _max[pk + "d%d" % cl])
	out["armour"] = _pip(UT.stat(ty, "armour"), _max[pk + "r%d" % cl])
	out["missile"] = _pip(missile_rating(ty), _max[pk + ("mA" if art else "mF")])
	out["speed"] = _pip(UT.stat(ty, "run"), _max[pk + "run"])
	return out


## Damage x (100 + armour piercing) per reload tick x 1000 (0: no missiles).
static func missile_rating(ty: int) -> int:
	if UT.stat(ty, "m_ammo") <= 0 or UT.stat(ty, "m_damage") <= 0:
		return 0
	return UT.stat(ty, "m_damage") * (100 + UT.stat(ty, "m_ap")) * 1000 / (100 * maxi(UT.stat(ty, "m_reload"), 1))


static func _pip(v: int, mx: int) -> int:
	if v <= 0 or mx <= 0:
		return 0
	return clampi((v * 4 + mx / 2) / mx, 1, 4)


static func _prep() -> void:
	if not _max.is_empty():
		return
	for ty in UT.count():
		var pk := UT.pack_of(ty)  # (each setting's rows are measured among themselves)
		if not _max.has(pk + "run"):
			for c in 5:
				_max[pk + "a%d" % c] = 0
				_max[pk + "d%d" % c] = 0
				_max[pk + "r%d" % c] = 0
			_max[pk + "mF"] = 0
			_max[pk + "mA"] = 0
			_max[pk + "run"] = 0
		var cl := UT.cls(ty)
		var art := cl == UT.CLS_ART
		_max[pk + "a%d" % cl] = maxi(_max[pk + "a%d" % cl], UT.stat(ty, "m_damage") if art else UT.stat(ty, "attack"))
		_max[pk + "d%d" % cl] = maxi(_max[pk + "d%d" % cl], UT.stat(ty, "defence"))
		_max[pk + "r%d" % cl] = maxi(_max[pk + "r%d" % cl], UT.stat(ty, "armour"))
		var k := "mA" if art else "mF"
		_max[pk + k] = maxi(_max[pk + k], missile_rating(ty))
		if UT.stat(ty, "fixed") == 0:
			_max[pk + "run"] = maxi(_max[pk + "run"], UT.stat(ty, "run"))


## "Attack 3, defence 2, ..." for a hint.
static func pips_text(ty: int) -> String:
	var p := pips(ty)
	var parts: Array[String] = []
	for n in PIP_NAMES:
		if int(p[n]) > 0:
			parts.append("%s %d" % [n, int(p[n])])
	return "Out of 4 against its class: " + ", ".join(parts) + "."


static func classes_text(ty: int, good: bool) -> String:
	var names: Array[String] = []
	for c in (classes_good(ty) if good else classes_bad(ty)):
		names.append(CLASS_TEXT[c])
	if names.is_empty():
		return "Nothing in particular."
	return ("Good against " if good else "Weak against ") + ", ".join(names) + "."


# ------------------------------------------------ heroes and agents (8a) ---

## UI icon of a character row (char_kind 1-4 a hero: "crown", 5 assassin:
## "dagger", 6 diplomat: "scroll"); "" for any other row.
static func char_icon(ty: int) -> String:
	var g := str(UT.TYPES[ty].get("glyph", "")) if ty >= 0 else ""
	if g != "":
		return g  # (the West's four: hat, knife, cross, feathers)
	match UT.stat(ty, "char_kind"):
		1, 2, 3, 4:
			return "crown"
		5:
			return "dagger"
		6:
			return "scroll"
	return ""


## "Hero: Master of Horse, aura: ..." for a character row, derived from its
## fields (au_* / fall_* / duel / hidden / unarmed); "" for other rows.
static func char_text(ty: int) -> String:
	var ck := UT.stat(ty, "char_kind")
	if ck <= 0:
		return ""
	var nm := str(UT.TYPES[ty]["name"])
	var parts: Array[String] = []
	var pairs := [["au_hit", "foot melee to-hit +%d %%"], ["au_mor", "morale +%d a second"], ["au_rng", "missile range +%d %%"],
		["au_spr", "scatter -%d %%"], ["au_mom", "charge impact +%d %%"], ["au_rally", "routers rally +%d a second"],
		["au_climb", "ladders %d %% faster"], ["au_reload", "engines reload %d %% faster"],
		["au_batter", "ram and towers take %d %% less battering"], ["au_steady", "fear costs %d %% less morale"],
		["au_fear", "enemy units within 30 m lose %d morale a second"], ["parley_bonus", "parley +%d points against natives"],
		["sea_cq", "his fleet's captain steps up %d tier"]]
	for p in pairs:
		var v := UT.stat(ty, str(p[0]))
		if v != 0:
			parts.append(str(p[1]) % v)
	var roles: Array = UT.TYPES[ty].get("au_roles", [])
	if not roles.is_empty() and not parts.is_empty():
		parts[0] += " (only %s)" % ", ".join(roles)
	var kind := "Hero" if ck <= 4 else "Agent"
	var out := "%s: %s" % [kind, nm]
	if not parts.is_empty():
		var r := UT.stat(ty, "ch_r") / 1024
		out += ", aura%s: %s" % [(" (%d m)" % r) if r > 0 and ck != 4 else (" (the whole side)" if ck == 4 else ""), "; ".join(parts)]
	if ck == 5:
		out += ", hidden until he acts"
	if ck == 6:
		out += ", unarmed"
	if UT.stat(ty, "fall_r") > 0:
		out += ". If he falls, units near him lose heart"
	return out + "."


## The caracole's phase for the card and the floating marker (read only from the sim): "" when the unit is not caracoling,
## "Firing" (closing to fire), "Wheeling" (riding back), "Reloading 18 s" (pistol riders count the wait down; muskets: "Reloading").
static func caracole_text(sim, u: int) -> String:
	if sim.car_on == 0 or sim.u_car[u] == 0 or sim.u_state[u] != sim.U_READY:
		return ""
	match int(sim.u_car[u]):
		1:
			return "Firing"
		2:
			return "Wheeling"
	if int(sim.t_m_range[sim.u_type[u]]) <= sim.CAR_PISTOL_R:
		var left: int = maxi(sim.CAR_RELOAD - (sim.tick - sim.u_crk[u]), 0)
		return "Reloading %d s" % ((left + sim.TICKS_PER_SECOND - 1) / sim.TICKS_PER_SECOND)
	return "Reloading"
