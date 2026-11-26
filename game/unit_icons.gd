extends RefCounted
## Unit type symbols, drawn with a handful of canvas primitives (no textures)
## so they stay crisp at any size: a disc in the side colour with a white
## glyph. Used by the field markers (overlay.gd), the unit cards and the unit
## book. Icon ids come from the "icon" field of the unit type data.
##   0 heavy swords: tall shield and sword    1 light infantry: dagger, buckler
##   2 spear: shaft with leaf tip             3 pike: three long levelled pikes
##   4 bow: bow, string, arrow                5 javelin: two short shafts
##   6 cavalry: horseshoe                 7 bolt thrower: bow on a stock, bolt
##   8 stone thrower: frame, arm and stone 9 ammunition wagon: covered cart
##   10 camel: humped back, long neck       11 elephant: head, ears, trunk, tusks
##   12 camel archers: the camel and an arrow
##   13 light horse: horseshoe and a javelin  14 slingers: the sling's cords, a stone
##   15 general: his standard (pole, crossbar, banner, a wreath on top)
##   16 war dogs (handlers): a dog's head and a leash   17 the released pack: a running dog
##   18 scorpions: a small bolt engine on a tripod   19 gastraphetes: a bow on a stock, the belly rest
##   The West pack's glyphs (ids 23-34): 23 musketeers: a musket and a powder horn   24 rodeleros: a round targe, a sword behind
##   25 cutlass men: a cutlass and a boarding axe   26 buccaneers: a long fowling piece, a plumed hat
##   27 lancers: horseshoe and a pennoned lance   28 pistoleers: horseshoe and a flintlock pistol
##   29 culverins: a cannon on its carriage   30 fort gun: the same on a parapet   31 light guns: a short piece on a spoked wheel
##   32 native warriors: a war club and a feathered arrow   33 native bowmen: a short bow, a fletched arrow
##   34 the West general: a tricorne over crossed cutlasses (icon_of maps 15 to 34 while the West pack is active)
##   35-38 the West's characters: a sea captain's hat, a privateer's knife, a missionary's cross, a shaman's feathers
## Symbol ids above 99 carry a tier mark (see icon_of).

const UT := preload("res://sim/unit_types.gd")
const UIIcons := preload("res://game/ui_icons.gd")
const CData := preload("res://campaign/cdata.gd")
const GlyphBake := preload("res://game/glyph_bake.gd")

const SIDE_COLORS := [Color(0.35, 0.6, 1.0), Color(1.0, 0.36, 0.28)]
const ROUT_COLOR := Color(1.0, 0.9, 0.3)


## Symbol id of a unit type: the glyph ("icon" field) plus 100 per tier above
## the first, so every marker drawn from it carries the tier mark.
static func icon_of(ty: int) -> int:
	var g: int = UT.stat(ty, "icon")
	if g == 15 and CData.pack == "west":  # the general's standard is Rome's; the West's is a tricorne
		g = 34
	return g + 100 * (UT.tier_of(ty) - 1)


## Disc of radius r in `fill` with a dark rim and the glyph for `icon`;
## tiers 2 and 3 get one or two gold chevrons at the bottom of the disc.
static func draw_marker(ci: CanvasItem, icon: int, c: Vector2, r: float, fill: Color,
		glyph: Color = Color(1, 1, 1, 0.97)) -> void:
	ci.draw_circle(c, r, fill)
	ci.draw_arc(c, r, 0, TAU, 20, Color(0, 0, 0, 0.75), maxf(r * 0.11, 1.0), true)
	draw_glyph(ci, icon % 100, c, r * 0.72, glyph)
	var tier := icon / 100 + 1
	if tier > 1:
		draw_tier(ci, tier, c, r)


## The marker as a baked texture (2026-11-26: one draw call stands for the ten or so primitives of draw_marker, and every marker of one look
## is one texture, so the overlay's markers and the cards' batch): MK_PX square, the disc of radius MK_R in its middle (room round it for the
## rim and the tier's chevrons). Null while it bakes and in headless runs: the caller draws draw_marker.
const MK_PX := 96
const MK_R := 36.0
static var _mk := {}


static func marker_tex(icon: int, fill: Color, glyph: Color) -> Texture2D:
	var k := Vector3i(icon, int(fill.to_rgba32()), int(glyph.to_rgba32()))
	var t: Texture2D = _mk.get(k)
	if t != null:
		return t
	t = GlyphBake.bake("mk:%d|%s|%s" % [icon, fill.to_html(true), glyph.to_html(true)], Vector2i(MK_PX, MK_PX), func(ci: Control) -> void:
		draw_marker(ci, icon, Vector2(MK_PX, MK_PX) * 0.5, MK_R, fill, glyph))
	if t != null:
		_mk[k] = t
	return t


## Where the baked marker of radius r centred at c goes.
static func marker_rect(c: Vector2, r: float) -> Rect2:
	var h := r * float(MK_PX) * 0.5 / MK_R
	return Rect2(c - Vector2(h, h), Vector2(h, h) * 2.0)


## Tier mark: gold chevrons below the disc's centre (one for tier 2, two for
## tier 3), with a dark edge so they read on any side colour.
static func draw_tier(ci: CanvasItem, tier: int, c: Vector2, r: float) -> void:
	var gold := Color(1.0, 0.82, 0.25)
	var w := maxf(r * 0.2, 1.4)
	for k in tier - 1:
		var y := c.y + r * (0.98 - 0.36 * k)
		var pts := PackedVector2Array([Vector2(c.x - r * 0.5, y - r * 0.3), Vector2(c.x, y),
			Vector2(c.x + r * 0.5, y - r * 0.3)])
		ci.draw_polyline(pts, Color(0, 0, 0, 0.85), w + 2.0, true)
		ci.draw_polyline(pts, gold, w, true)


## The glyph alone, fitting in a circle of radius s around c.
static func draw_glyph(ci: CanvasItem, icon: int, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(s * 0.17, 1.0)
	match icon:
		0:  # tall shield, sword across it
			var sh := PackedVector2Array([c + Vector2(-0.55, -0.75) * s, c + Vector2(0.15, -0.75) * s,
				c + Vector2(0.15, 0.75) * s, c + Vector2(-0.55, 0.75) * s, c + Vector2(-0.55, -0.75) * s])
			ci.draw_polyline(sh, col, w, true)
			ci.draw_line(c + Vector2(0.55, -0.9) * s, c + Vector2(0.55, 0.65) * s, col, w, true)
			ci.draw_line(c + Vector2(0.3, 0.42) * s, c + Vector2(0.8, 0.42) * s, col, w, true)
		1:  # small round buckler and a short blade
			ci.draw_arc(c + Vector2(-0.38, 0.25) * s, 0.42 * s, 0, TAU, 14, col, w, true)
			ci.draw_line(c + Vector2(-0.1, -0.1) * s, c + Vector2(0.75, -0.85) * s, col, w, true)
			ci.draw_line(c + Vector2(0.05, -0.45) * s, c + Vector2(0.35, -0.15) * s, col, w, true)
		2:  # one spear with a leaf-shaped tip
			ci.draw_line(c + Vector2(0, 0.95) * s, c + Vector2(0, -0.35) * s, col, w, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.98) * s,
				c + Vector2(0.28, -0.4) * s, c + Vector2(0, -0.25) * s, c + Vector2(-0.28, -0.4) * s]), col)
		3:  # three long pikes, levelled diagonally
			for k in 3:
				var o := Vector2(-0.4 + 0.4 * k, 0.0) * s
				ci.draw_line(c + o + Vector2(-0.35, 0.95) * s, c + o + Vector2(0.35, -0.75) * s, col, w * 0.85, true)
				if s < 10.0:
					# (A marker this small: the tip's triangle is under 4 px2 and the triangulator refuses it, "Invalid polygon
					# data"; a short heavy stroke reads the same.)
					ci.draw_line(c + o + Vector2(0.37, -0.76) * s, c + o + Vector2(0.45, -0.98) * s, col, w * 1.6, true)
				else:
					ci.draw_colored_polygon(PackedVector2Array([c + o + Vector2(0.45, -0.98) * s,
						c + o + Vector2(0.48, -0.66) * s, c + o + Vector2(0.24, -0.72) * s]), col)
		4:  # bow, string and an arrow
			ci.draw_arc(c + Vector2(-0.35, 0) * s, 0.95 * s, -1.15, 1.15, 12, col, w, true)
			ci.draw_line(c + Vector2(0.03, -0.87) * s, c + Vector2(0.03, 0.87) * s, col, w * 0.6, true)
			ci.draw_line(c + Vector2(-0.6, 0) * s, c + Vector2(0.85, 0) * s, col, w * 0.8, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.98, 0) * s,
				c + Vector2(0.68, -0.2) * s, c + Vector2(0.68, 0.2) * s]), col)
		5:  # two short javelins, crossed
			for sg in [-1.0, 1.0]:
				var a := c + Vector2(-0.7 * sg, 0.75) * s
				var b := c + Vector2(0.55 * sg, -0.6) * s
				ci.draw_line(a, b, col, w * 0.85, true)
				var d := (b - a).normalized()
				var n := Vector2(-d.y, d.x)
				ci.draw_colored_polygon(PackedVector2Array([b + d * 0.35 * s,
					b + n * 0.17 * s, b - n * 0.17 * s]), col)
		6:  # horseshoe with nail holes
			ci.draw_arc(c + Vector2(0, 0.1) * s, 0.68 * s, PI * 0.85, PI * 2.15, 14, col, w * 1.35, true)
			ci.draw_line(c + Vector2(-0.66, 0.25) * s, c + Vector2(-0.6, 0.85) * s, col, w * 1.35, true)
			ci.draw_line(c + Vector2(0.66, 0.25) * s, c + Vector2(0.6, 0.85) * s, col, w * 1.35, true)
		7:  # bolt thrower: a wide bow on a stock, the bolt laid on it
			ci.draw_arc(c + Vector2(0, 0.55) * s, 0.95 * s, -PI * 0.86, -PI * 0.14, 12, col, w, true)
			ci.draw_line(c + Vector2(0, -0.05) * s, c + Vector2(0, 0.95) * s, col, w * 1.3, true)
			ci.draw_line(c + Vector2(-0.82, 0.08) * s, c + Vector2(0, 0.45) * s, col, w * 0.55, true)
			ci.draw_line(c + Vector2(0.82, 0.08) * s, c + Vector2(0, 0.45) * s, col, w * 0.55, true)
			ci.draw_line(c + Vector2(0, 0.6) * s, c + Vector2(0, -0.7) * s, col, w * 0.8, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.98) * s,
				c + Vector2(0.2, -0.66) * s, c + Vector2(-0.2, -0.66) * s]), col)
		8:  # stone thrower: low frame, arm raised, stone in the sling
			ci.draw_line(c + Vector2(-0.85, 0.7) * s, c + Vector2(0.85, 0.7) * s, col, w * 1.2, true)
			ci.draw_line(c + Vector2(0.45, 0.7) * s, c + Vector2(0.3, 0.15) * s, col, w, true)
			ci.draw_line(c + Vector2(-0.5, 0.7) * s, c + Vector2(0.3, 0.15) * s, col, w * 0.8, true)
			ci.draw_line(c + Vector2(-0.25, 0.62) * s, c + Vector2(0.45, -0.55) * s, col, w * 1.1, true)
			ci.draw_circle(c + Vector2(0.55, -0.72) * s, 0.24 * s, col)
		9:  # ammunition wagon: covered cart on two wheels, a shaft in front
			ci.draw_arc(c + Vector2(-0.12, 0.05) * s, 0.62 * s, PI, TAU, 12, col, w, true)
			ci.draw_line(c + Vector2(-0.74, 0.05) * s, c + Vector2(0.5, 0.05) * s, col, w, true)
			ci.draw_line(c + Vector2(-0.74, 0.4) * s, c + Vector2(0.5, 0.4) * s, col, w, true)
			ci.draw_arc(c + Vector2(-0.42, 0.68) * s, 0.22 * s, 0, TAU, 10, col, w * 0.8, true)
			ci.draw_arc(c + Vector2(0.22, 0.68) * s, 0.22 * s, 0, TAU, 10, col, w * 0.8, true)
			ci.draw_line(c + Vector2(0.5, 0.3) * s, c + Vector2(0.95, 0.45) * s, col, w * 0.8, true)
		10, 12:  # camel from the side: legs, a humped back, a long neck up to the head
			ci.draw_arc(c + Vector2(-0.2, 0.1) * s, 0.45 * s, PI * 1.05, PI * 1.95, 10, col, w * 1.2, true)
			ci.draw_line(c + Vector2(-0.62, 0.15) * s, c + Vector2(0.25, 0.15) * s, col, w, true)
			ci.draw_line(c + Vector2(-0.5, 0.15) * s, c + Vector2(-0.55, 0.85) * s, col, w * 0.8, true)
			ci.draw_line(c + Vector2(0.15, 0.15) * s, c + Vector2(0.2, 0.85) * s, col, w * 0.8, true)
			ci.draw_line(c + Vector2(0.25, 0.15) * s, c + Vector2(0.55, -0.55) * s, col, w, true)
			ci.draw_line(c + Vector2(0.55, -0.55) * s, c + Vector2(0.85, -0.5) * s, col, w * 1.2, true)
			if icon == 12:
				ci.draw_line(c + Vector2(-0.9, -0.75) * s, c + Vector2(0.1, -0.75) * s, col, w * 0.7, true)
				ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.3, -0.75) * s,
					c + Vector2(0.05, -0.92) * s, c + Vector2(0.05, -0.58) * s]), col)
		13:  # light horse: a smaller horseshoe and a javelin over it
			ci.draw_arc(c + Vector2(-0.1, 0.3) * s, 0.5 * s, PI * 0.85, PI * 2.15, 12, col, w * 1.2, true)
			ci.draw_line(c + Vector2(-0.58, 0.42) * s, c + Vector2(-0.54, 0.9) * s, col, w * 1.2, true)
			ci.draw_line(c + Vector2(0.38, 0.42) * s, c + Vector2(0.34, 0.9) * s, col, w * 1.2, true)
			ci.draw_line(c + Vector2(-0.85, -0.1) * s, c + Vector2(0.55, -0.75) * s, col, w * 0.8, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.92, -0.92) * s,
				c + Vector2(0.48, -0.88) * s, c + Vector2(0.64, -0.6) * s]), col)
		14:  # sling: two cords from the hand down to the pouch, a stone flying off
			ci.draw_line(c + Vector2(-0.55, -0.8) * s, c + Vector2(-0.35, 0.55) * s, col, w * 0.8, true)
			ci.draw_line(c + Vector2(-0.45, -0.8) * s, c + Vector2(0.15, 0.55) * s, col, w * 0.8, true)
			ci.draw_arc(c + Vector2(-0.1, 0.6) * s, 0.28 * s, 0, PI, 8, col, w * 1.1, true)
			ci.draw_circle(c + Vector2(0.6, -0.35) * s, 0.22 * s, col)
		15:  # the general's standard: pole, crossbar, a banner hanging from it, a wreath on top
			ci.draw_line(c + Vector2(0, -0.6) * s, c + Vector2(0, 0.95) * s, col, w, true)
			ci.draw_line(c + Vector2(-0.62, -0.42) * s, c + Vector2(0.62, -0.42) * s, col, w, true)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-0.52, -0.42) * s, c + Vector2(-0.52, 0.28) * s,
				c + Vector2(0, 0.1) * s, c + Vector2(0.52, 0.28) * s, c + Vector2(0.52, -0.42) * s]), col, w * 0.9, true)
			ci.draw_arc(c + Vector2(0, -0.78) * s, 0.17 * s, 0, TAU, 10, col, w * 0.8, true)
		16, 17:  # a dog's head in profile: skull, muzzle, a pricked ear, the jaw
			ci.draw_arc(c + Vector2(-0.15, -0.1) * s, 0.42 * s, PI * 0.6, PI * 2.1, 12, col, w, true)
			ci.draw_line(c + Vector2(0.22, -0.3) * s, c + Vector2(0.88, -0.05) * s, col, w, true)
			ci.draw_line(c + Vector2(0.88, -0.05) * s, c + Vector2(0.75, 0.18) * s, col, w, true)
			ci.draw_line(c + Vector2(0.75, 0.18) * s, c + Vector2(0.2, 0.2) * s, col, w, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.35, -0.45) * s,
				c + Vector2(-0.05, -0.98) * s, c + Vector2(0.05, -0.42) * s]), col)
			if icon == 16:  # the handlers: a leash from the collar
				ci.draw_polyline(PackedVector2Array([c + Vector2(-0.3, 0.3) * s, c + Vector2(-0.55, 0.65) * s,
					c + Vector2(-0.95, 0.75) * s]), col, w * 0.7, true)
				ci.draw_line(c + Vector2(-0.5, 0.25) * s, c + Vector2(-0.1, 0.38) * s, col, w * 1.2, true)
			else:  # the pack loose: speed lines
				for k in 2:
					ci.draw_line(c + Vector2(-0.95, 0.35 + 0.25 * k) * s, c + Vector2(-0.45, 0.35 + 0.25 * k) * s,
						col, w * 0.7, true)
		18:  # scorpion: a small bow on a short stock, the bolt laid on it, a tripod under it
			ci.draw_arc(c + Vector2(0, 0.05) * s, 0.62 * s, -PI * 0.86, -PI * 0.14, 10, col, w, true)
			ci.draw_line(c + Vector2(0, -0.6) * s, c + Vector2(0, 0.25) * s, col, w * 0.8, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.9) * s,
				c + Vector2(0.17, -0.6) * s, c + Vector2(-0.17, -0.6) * s]), col)
			ci.draw_line(c + Vector2(0, 0.25) * s, c + Vector2(-0.6, 0.92) * s, col, w * 0.85, true)
			ci.draw_line(c + Vector2(0, 0.25) * s, c + Vector2(0.6, 0.92) * s, col, w * 0.85, true)
			ci.draw_line(c + Vector2(0, 0.25) * s, c + Vector2(0, 0.95) * s, col, w * 0.85, true)
		19:  # gastraphetes: a bow across a long stock, the curved belly rest at its end
			ci.draw_arc(c + Vector2(0, -0.05) * s, 0.8 * s, -PI * 0.88, -PI * 0.12, 12, col, w, true)
			ci.draw_line(c + Vector2(0, -0.95) * s, c + Vector2(0, 0.62) * s, col, w * 1.1, true)
			ci.draw_line(c + Vector2(-0.76, -0.3) * s, c + Vector2(0, 0.05) * s, col, w * 0.55, true)
			ci.draw_line(c + Vector2(0.76, -0.3) * s, c + Vector2(0, 0.05) * s, col, w * 0.55, true)
			ci.draw_arc(c + Vector2(0, 0.95) * s, 0.36 * s, -PI * 0.95, -PI * 0.05, 8, col, w * 1.1, true)
		11:  # elephant's head from the front: ears, trunk curling down, tusks
			ci.draw_arc(c + Vector2(0, -0.2) * s, 0.38 * s, 0, TAU, 14, col, w, true)
			ci.draw_arc(c + Vector2(-0.6, -0.2) * s, 0.3 * s, PI * 0.5, PI * 1.5, 10, col, w, true)
			ci.draw_arc(c + Vector2(0.6, -0.2) * s, 0.3 * s, -PI * 0.5, PI * 0.5, 10, col, w, true)
			ci.draw_polyline(PackedVector2Array([c + Vector2(0, 0.15) * s, c + Vector2(0, 0.65) * s,
				c + Vector2(0.2, 0.9) * s]), col, w * 1.1, true)
			ci.draw_line(c + Vector2(-0.22, 0.1) * s, c + Vector2(-0.45, 0.55) * s, col, w * 0.7, true)
			ci.draw_line(c + Vector2(0.22, 0.1) * s, c + Vector2(0.45, 0.55) * s, col, w * 0.7, true)
		23:  # musketeers: a musket at a slant (thick stock, thin long barrel, the lock's cock, a ramrod)
			ci.draw_line(c + Vector2(-0.9, 0.9) * s, c + Vector2(-0.2, 0.2) * s, col, w * 2.4, true)
			ci.draw_line(c + Vector2(-0.2, 0.2) * s, c + Vector2(0.95, -0.95) * s, col, w * 0.8, true)
			ci.draw_line(c + Vector2(-0.05, 0.4) * s, c + Vector2(0.6, -0.25) * s, col, w * 0.55, true)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-0.15, 0.0) * s, c + Vector2(-0.4, -0.3) * s,
				c + Vector2(-0.2, -0.38) * s]), col, w * 0.9, true)
		24:  # rodeleros: a round targe (rim, boss) with a sword behind it
			ci.draw_arc(c + Vector2(-0.05, 0.05) * s, 0.58 * s, 0, TAU, 16, col, w, true)
			ci.draw_circle(c + Vector2(-0.05, 0.05) * s, 0.17 * s, col)
			ci.draw_line(c + Vector2(0.9, -0.9) * s, c + Vector2(0.4, -0.4) * s, col, w * 0.95, true)
			ci.draw_line(c + Vector2(-0.45, 0.5) * s, c + Vector2(-0.78, 0.83) * s, col, w * 0.95, true)
			ci.draw_line(c + Vector2(-0.82, 0.45) * s, c + Vector2(-0.45, 0.82) * s, col, w * 0.95, true)
		25:  # cutlass men: a curved cutlass crossed with a boarding axe
			ci.draw_polyline(PackedVector2Array([c + Vector2(-0.45, 0.5) * s, c + Vector2(0.0, 0.1) * s,
				c + Vector2(0.45, -0.35) * s, c + Vector2(0.62, -0.62) * s, c + Vector2(0.88, -0.95) * s]), col, w * 1.1, true)
			ci.draw_line(c + Vector2(-0.88, 0.88) * s, c + Vector2(-0.5, 0.5) * s, col, w * 1.3, true)
			ci.draw_line(c + Vector2(-0.82, 0.2) * s, c + Vector2(-0.2, 0.82) * s, col, w, true)
			ci.draw_line(c + Vector2(0.85, 0.85) * s, c + Vector2(-0.4, -0.5) * s, col, w, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.35, -0.38) * s, c + Vector2(-0.98, -0.1) * s,
				c + Vector2(-0.82, -0.7) * s, c + Vector2(-0.55, -0.9) * s, c + Vector2(-0.3, -0.62) * s]), col)
		26:  # buccaneers: a wide plumed hat over a long thin fowling piece
			ci.draw_line(c + Vector2(-0.95, 0.95) * s, c + Vector2(-0.45, 0.78) * s, col, w * 1.9, true)
			ci.draw_line(c + Vector2(-0.45, 0.78) * s, c + Vector2(1.0, 0.1) * s, col, w * 0.65, true)
			ci.draw_line(c + Vector2(-0.4, 0.72) * s, c + Vector2(-0.5, 0.45) * s, col, w * 0.8, true)
			ci.draw_line(c + Vector2(-0.95, -0.2) * s, c + Vector2(0.55, -0.2) * s, col, w * 1.1, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.6, -0.25) * s, c + Vector2(-0.5, -0.65) * s,
				c + Vector2(-0.1, -0.65) * s, c + Vector2(0.0, -0.25) * s]), col)
			ci.draw_polyline(PackedVector2Array([c + Vector2(0.0, -0.65) * s, c + Vector2(0.45, -0.95) * s,
				c + Vector2(0.8, -0.7) * s]), col, w * 0.7, true)
		27:  # lancers: a horseshoe and a long lance with a swallow-tailed pennon
			ci.draw_arc(c + Vector2(-0.3, 0.3) * s, 0.5 * s, PI * 0.85, PI * 2.15, 12, col, w * 1.3, true)
			ci.draw_line(c + Vector2(-0.78, 0.42) * s, c + Vector2(-0.72, 0.9) * s, col, w * 1.3, true)
			ci.draw_line(c + Vector2(0.18, 0.42) * s, c + Vector2(0.12, 0.9) * s, col, w * 1.3, true)
			ci.draw_line(c + Vector2(0.6, 0.95) * s, c + Vector2(0.6, -0.9) * s, col, w * 0.85, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.6, -0.88) * s, c + Vector2(0.0, -0.78) * s,
				c + Vector2(0.18, -0.64) * s, c + Vector2(0.0, -0.46) * s, c + Vector2(0.6, -0.4) * s]), col)
		28:  # pistoleers: a horseshoe and a flintlock pistol over it
			ci.draw_arc(c + Vector2(0.2, 0.4) * s, 0.45 * s, PI * 0.85, PI * 2.15, 12, col, w * 1.3, true)
			ci.draw_line(c + Vector2(-0.22, 0.5) * s, c + Vector2(-0.18, 0.95) * s, col, w * 1.3, true)
			ci.draw_line(c + Vector2(0.62, 0.5) * s, c + Vector2(0.58, 0.95) * s, col, w * 1.3, true)
			ci.draw_line(c + Vector2(-0.6, -0.55) * s, c + Vector2(0.95, -0.55) * s, col, w * 1.3, true)
			ci.draw_line(c + Vector2(-0.55, -0.5) * s, c + Vector2(-0.85, 0.05) * s, col, w * 2.2, true)
			ci.draw_line(c + Vector2(-0.35, -0.6) * s, c + Vector2(-0.5, -0.88) * s, col, w * 0.9, true)
		29, 30:  # a cannon on a wheeled carriage, muzzle up-left; the fort gun on a parapet
			var oy := -0.14 if icon == 30 else 0.0
			var wr := 0.3 if icon == 30 else 0.36
			ci.draw_line(c + Vector2(0.35, 0.05 + oy) * s, c + Vector2(-0.78, -0.62 + oy) * s, col, w * 2.4, true)
			ci.draw_line(c + Vector2(-0.68, -0.77 + oy) * s, c + Vector2(-0.9, -0.4 + oy) * s, col, w * 1.3, true)
			ci.draw_line(c + Vector2(0.2, 0.3 + oy) * s, c + Vector2(0.95, 0.72 + oy) * s, col, w * 1.1, true)
			ci.draw_arc(c + Vector2(0.0, 0.5 + oy) * s, wr * s, 0, TAU, 12, col, w, true)
			ci.draw_circle(c + Vector2(0.0, 0.5 + oy) * s, 0.1 * s, col)
			if icon == 30:
				ci.draw_polyline(PackedVector2Array([c + Vector2(-0.98, 0.78) * s, c + Vector2(-0.98, 0.6) * s,
					c + Vector2(-0.62, 0.6) * s, c + Vector2(-0.62, 0.9) * s, c + Vector2(0.62, 0.9) * s,
					c + Vector2(0.62, 0.6) * s, c + Vector2(0.98, 0.6) * s, c + Vector2(0.98, 0.78) * s]), col, w, true)
		31:  # light guns: a short piece on a spoked wheel, the trail on the ground
			ci.draw_line(c + Vector2(0.15, -0.1) * s, c + Vector2(-0.75, -0.45) * s, col, w * 2.0, true)
			ci.draw_arc(c + Vector2(0.05, 0.4) * s, 0.5 * s, 0, TAU, 14, col, w, true)
			for k in 3:
				var a := PI * k / 3.0 + 0.3
				ci.draw_line(c + Vector2(0.05, 0.4) * s - Vector2(cos(a), sin(a)) * 0.5 * s,
					c + Vector2(0.05, 0.4) * s + Vector2(cos(a), sin(a)) * 0.5 * s, col, w * 0.7, true)
			ci.draw_line(c + Vector2(0.4, 0.2) * s, c + Vector2(0.95, 0.85) * s, col, w, true)
		32:  # native warriors: a war club (macana) with a flared head, a feathered arrow across it
			ci.draw_line(c + Vector2(-0.6, 0.9) * s, c + Vector2(0.35, -0.45) * s, col, w * 1.1, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.15, -0.35) * s, c + Vector2(0.55, -0.15) * s,
				c + Vector2(0.98, -0.78) * s, c + Vector2(0.7, -0.98) * s, c + Vector2(0.3, -0.8) * s]), col)
			ci.draw_line(c + Vector2(-0.95, -0.2) * s, c + Vector2(0.25, 0.7) * s, col, w * 0.7, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.5, 0.88) * s, c + Vector2(0.1, 0.8) * s,
				c + Vector2(0.35, 0.5) * s]), col)
			ci.draw_line(c + Vector2(-0.95, -0.2) * s, c + Vector2(-0.95, -0.62) * s, col, w * 0.7, true)
			ci.draw_line(c + Vector2(-0.75, -0.06) * s, c + Vector2(-0.75, -0.48) * s, col, w * 0.7, true)
		33:  # native bowmen: a short bow slanted, a fletched arrow (three feathers at the nock)
			var q := -0.6
			ci.draw_arc(c + Vector2(-0.28, 0.0).rotated(q) * s, 0.78 * s, -1.2 + q, 1.2 + q, 12, col, w, true)
			var b0 := Vector2(-0.28 + cos(1.2) * 0.78, sin(1.2) * 0.78).rotated(q)
			var b1 := Vector2(-0.28 + cos(1.2) * 0.78, -sin(1.2) * 0.78).rotated(q)
			ci.draw_line(c + b0 * s, c + b1 * s, col, w * 0.6, true)
			ci.draw_line(c + Vector2(-0.7, 0).rotated(q) * s, c + Vector2(0.75, 0).rotated(q) * s, col, w * 0.8, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(1.0, 0).rotated(q) * s,
				c + Vector2(0.7, -0.18).rotated(q) * s, c + Vector2(0.7, 0.18).rotated(q) * s]), col)
			for k in 2:
				var fx := -0.58 + 0.2 * k
				ci.draw_line(c + Vector2(fx, 0).rotated(q) * s, c + Vector2(fx - 0.2, -0.24).rotated(q) * s, col, w * 0.7, true)
				ci.draw_line(c + Vector2(fx, 0).rotated(q) * s, c + Vector2(fx - 0.2, 0.24).rotated(q) * s, col, w * 0.7, true)
		34:  # the West general: a captain's tricorne over crossed cutlasses
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.98, 0.0) * s, c + Vector2(-0.55, -0.55) * s,
				c + Vector2(-0.3, -0.92) * s, c + Vector2(0.3, -0.92) * s, c + Vector2(0.55, -0.55) * s,
				c + Vector2(0.98, 0.0) * s, c + Vector2(0.0, -0.18) * s]), col)
			for sg in [-1.0, 1.0]:
				ci.draw_polyline(PackedVector2Array([c + Vector2(-0.8 * sg, 0.95) * s, c + Vector2(-0.1 * sg, 0.45) * s,
					c + Vector2(0.45 * sg, 0.15) * s, c + Vector2(0.78 * sg, 0.1) * s]), col, w, true)
		35, 36, 37, 38:  # the West's characters (batch 3): a captain's hat, a privateer's knife, a cross, feathers
			UIIcons.draw_icon(ci, ["hat", "knife", "cross", "feathers"][icon - 35], Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0), col)
		20, 21, 22:  # heroes and agents (sim/unit_types.gd CHARS): crown, dagger, scroll (game/ui_icons.gd)
			UIIcons.draw_icon(ci, ["crown", "dagger", "scroll"][icon - 20], Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0), col)
		40, 41, 42:  # sea (game/sea_hud.gd): 40 a small sailer (a hull, one mast, a fore-and-aft sail), 41 a ship (two masts, square sails), 42 a ship of the line (three masts, a row of gunports)
			var hl := PackedVector2Array([c + Vector2(-0.95, 0.35) * s, c + Vector2(0.95, 0.35) * s, c + Vector2(0.62, 0.8) * s, c + Vector2(-0.62, 0.8) * s])
			ci.draw_colored_polygon(hl, col)
			var nm := 1 if icon == 40 else (2 if icon == 41 else 3)
			for mi in nm:
				var mx := (-0.55 + 0.55 * mi) * s if nm == 3 else ((-0.3 + 0.6 * mi) * s if nm == 2 else 0.0)
				ci.draw_line(Vector2(c.x + mx, c.y - 0.9 * s), Vector2(c.x + mx, c.y + 0.35 * s), col, w * 0.8, true)
				var sw := (0.34 if nm == 3 else (0.4 if nm == 2 else 0.5)) * s
				if icon == 40:
					ci.draw_colored_polygon(PackedVector2Array([Vector2(c.x + mx + 0.05 * s, c.y - 0.85 * s), Vector2(c.x + mx + 0.05 * s + sw, c.y + 0.25 * s),
						Vector2(c.x + mx + 0.05 * s, c.y + 0.25 * s)]), col)
				else:
					ci.draw_rect(Rect2(c.x + mx - sw * 0.5, c.y - 0.78 * s, sw, 0.9 * s), col, false, w * 0.9)
			if icon == 42:
				for gi in 4:
					ci.draw_circle(c + Vector2(-0.5 + 0.33 * gi, 0.52) * s, s * 0.07, Color(0, 0, 0, 0.8))
		43:  # a galley: a long low hull, a ram at the bow and oars
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.95, 0.15) * s, c + Vector2(0.75, 0.15) * s, c + Vector2(1.0, 0.0) * s, c + Vector2(0.75, 0.4) * s,
				c + Vector2(-0.8, 0.4) * s]), col)
			for oi in 5:
				var ox := (-0.6 + 0.3 * oi) * s
				ci.draw_line(c + Vector2(ox, 0.4 * s), c + Vector2(ox - 0.18 * s, 0.9 * s), col, w * 0.7, true)
			ci.draw_line(c + Vector2(-0.1, 0.15) * s, c + Vector2(-0.1, -0.75) * s, col, w * 0.7, true)
			ci.draw_rect(Rect2(c + Vector2(-0.35, -0.7) * s, Vector2(0.5, 0.45) * s), col, false, w * 0.8)
		44:  # a dugout canoe: a slender crescent and a paddle
			ci.draw_arc(c + Vector2(0, -0.35) * s, 0.95 * s, 0.35, PI - 0.35, 12, col, w * 1.5, true)
			ci.draw_line(c + Vector2(0.15, -0.2) * s, c + Vector2(0.65, 0.85) * s, col, w * 0.8, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.55, 0.7) * s, c + Vector2(0.85, 0.8) * s, c + Vector2(0.7, 1.0) * s]), col)
		45:  # a fire ship: a hull under a flame
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.9, 0.4) * s, c + Vector2(0.9, 0.4) * s, c + Vector2(0.6, 0.85) * s, c + Vector2(-0.6, 0.85) * s]), col)
			UIIcons.draw_icon(ci, "fire", Rect2(c + Vector2(-0.55, -0.95) * s, Vector2(1.1, 1.3) * s), col)
		_:
			ci.draw_circle(c, s * 0.3, col)

