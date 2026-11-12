extends RefCounted
## The fall of an army's commander (2026-11-12; docs/design/ui.md "The fallen card"; campaign_rules.md "Rout losses,
## shattered armies, landless armies (as built, 2026-11-12)"): a still panel with the faction's mark, a title
## ("Shattered: the army is destroyed", "Melted away") and the line of the army's end (army_lost_text). Shown on the
## battle result card for an army of the battle destroyed after it, and in the turn summary for the viewer's own armies
## lost and the enemy armies the viewer destroyed. View only: it reads the events.
##
## Hook for an animation later (the owner: "in Rome there is an animation that shows the commander being killed"): a
## scene path set in ANIMATION (a Control whose script has `func play(e: Dictionary) -> void`) is instanced in place of
## the still mark and played with the event; empty today, so the still panel is all.

const CData := preload("res://campaign/cdata.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")

const ANIMATION := ""   # (the hook: res:// path of the commander's-fall scene; "" the still mark)


## Event e is an army's end the card shows: shattered, melted, or destroyed with a reason (version 10).
static func is_fall(e: Dictionary) -> bool:
	var k := str(e.get("k", ""))
	return k == "shattered" or k == "melted" or (k == "destroyed" and e.has("why"))


static func title(e: Dictionary) -> String:
	match str(e.get("k", "")):
		"melted":
			return "Melted away"
		"shattered":
			return "Shattered: the army is destroyed"
	return "The army is destroyed"


## The card of event e (is_fall).
static func make(e: Dictionary) -> Control:
	var p := Kit.panel(Color(0.16, 0.06, 0.05, 0.9), 10)
	p.name = "fallen_card"
	var h := Kit.hbox(12)
	p.add_child(h)
	var mark: Control = null
	if ANIMATION != "" and ResourceLoader.exists(ANIMATION):
		mark = (load(ANIMATION) as PackedScene).instantiate() as Control
		if mark != null and mark.has_method("play"):
			mark.call_deferred("play", e)
	if mark == null:
		mark = Kit.faction_mark(int(e["f"]), 64.0)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(mark)
	var v := Kit.vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	var tl := Kit.label(title(e), Kit.FONT, Kit.COL_BAD, true)
	tl.name = "fallen_title"
	v.add_child(tl)
	var ll := Kit.label(army_lost_text(e), Kit.FONT_SMALL, Color.WHITE, true)
	ll.name = "fallen_line"
	v.add_child(ll)
	return p


## The line of an army gone (event shattered, destroyed with "why", melted): "A Roman army was destroyed at Capua by
## Carthage: routed far from friendly ground, 80 of 640 men left; its general slain." A hero attached names it ("The
## army of Gaius Marius"); his own fate is the character rules' (wounded to a city of ours, or taken: its own line).
static func army_lost_text(e: Dictionary) -> String:
	var fx: Dictionary = CData.FACTIONS[int(e["f"])]
	var name := "The army of %s" % str(e["hero"]) if str(e.get("hero", "")) != "" else "A %s army" % str(fx["adj"])
	var place := str(CData.REGIONS[maxi(int(e["r"]), 0)]["city"])
	var cmd := "; its general slain" if int(e.get("gen", 0)) != 0 else ""
	if str(e["k"]) == "melted":
		return "%s has melted away near %s: no land left to hold, no pay, no recruits%s." % [name, place,
			"; its general is gone with it" if cmd != "" else ""]
	var why := ""
	match str(e.get("why", "")):
		"floor":
			why = "routed far from friendly ground, %d of %d men left" % [int(e["men"]), int(e.get("men0", 0))]
		"twice":
			why = "caught again after falling back once this turn"
		"rout":
			why = "the pursuit took its last men"
		_:
			why = "nowhere to retreat"
	var by := " by %s" % CData.faction_name(int(e["by"])) if e.has("by") and int(e["by"]) >= -1 else ""
	return "%s was destroyed at %s%s: %s%s." % [name, place, by, why, cmd]
