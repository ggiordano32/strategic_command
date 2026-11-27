extends Control
## The campaign map's mini map (view only): a small inked chart of the whole map in a thin wood and brass frame, at the
## top right under the top bar (the bottom corners hold the map key, the hint and End turn, the top left the lesson card
## and the story strip, the right edge the side panel: when that opens the chart moves left of it, and it hides when
## no free spot is left).
## It draws what the main map draws and nothing more: regions tinted by the owner as the player knows him (never seen:
## plain parchment, FogView.shown_owner), armies, fleets and pending battles only in sight (FogView.*_seen, from the
## state the overlay shows), a hurricane's disc and forecast band, the selection ringed, and the main view's rectangle.
## The land texture is painted once into a SubViewport from the main map's cached meshes (MapView.land_meshes /
## cell_meshes) and again only when an owner as shown or the size changes (`rebuilds` counts them); the marks and the
## box are a plain redraw. A tap centres the main map, a drag pans it with the box following; wheel and pinch do nothing.
## A tab below the frame folds it to a small tab; the choice is per device (user://settings.cfg, [ui] mini_map).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CStorm := preload("res://campaign/cstorm.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")
const FogView := preload("res://game/campaign/fog_view.gd")

const MARGIN := 8.0
const PAD := 4.0                 # the frame's width
const TAB_W := 44.0
const TAB_H := 24.0
const SEA := Color(0.60, 0.69, 0.69)
const PARCH := Color(0.90, 0.83, 0.66)
const INK := Color(0.16, 0.12, 0.08)
const WOOD := Color(0.20, 0.12, 0.07)
const BRASS := Color(0.78, 0.60, 0.28)
const TINT := 0.55

static var pref_path := "user://settings.cfg"

var screen                        # the campaign screen
var folded := false
var persist := true
var rebuilds := 0                 # how often the land texture was painted
var chart := Rect2()              # the chart's rectangle in this control's own space
var _tex_long := 0
var _sv: SubViewport
var _painter: Node2D
var _owners := PackedInt32Array()
var _built_sig := []
var _marks: Array = []            # {p map px, k 0 army 1 fleet 2 battle, f faction, own 0/1, id}
var _box := Rect2()
var _frame := 0
var _drag := false
var _long := 0.0
var _pref_read := false


func _init(p_screen) -> void:
	screen = p_screen
	name = "mini_map"
	mouse_filter = Control.MOUSE_FILTER_STOP
	_sv = SubViewport.new()
	_sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sv.transparent_bg = false
	_sv.disable_3d = true
	add_child(_sv)
	_painter = Painter.new()
	_sv.add_child(_painter)


## The painter in the SubViewport: sea, land, then each territory in its tint, inked.
class Painter extends Node2D:
	var tints: Array = []   # per region: Color, or alpha 0 for none
	var k := 1.0

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, Geo.SIZE), SEA)
		# (the main map's own cache key: another size would rebuild its meshes)
		for m in MapView.land_meshes(Vector2(CGrid.width(), CGrid.height()) * float(CGrid.cell_px())):
			draw_mesh(m, null, Transform2D.IDENTITY, PARCH)
		for r in tints.size():
			var c: Color = tints[r]
			if c.a <= 0.0:
				continue
			for m in MapView.cell_meshes(r):
				draw_mesh(m, null, Transform2D.IDENTITY, c)
		var w := 1.1 / k
		for r in tints.size():
			for piece in Geo.cell(r):
				var pts := PackedVector2Array(piece)
				if pts.size() > 2:
					pts.append(pts[0])
					draw_polyline(pts, Color(INK, 0.28), w * 0.7, true)
		for poly in Geo.lands() + Geo.islands():
			var pts2 := PackedVector2Array(poly)
			if pts2.size() > 2:
				pts2.append(pts2[0])
				draw_polyline(pts2, Color(INK, 0.85), w * 1.3, true)


## Phones keep it folded in portrait.
static func _default_folded(vp: Vector2) -> bool:
	return minf(vp.x, vp.y) < 600.0 and vp.y > vp.x


func _load_folded(def: bool) -> bool:
	var cf := ConfigFile.new()
	if cf.load(pref_path) != OK:
		return def
	return int(cf.get_value("ui", "mini_map", 0 if def else 1)) == 0


func _save_folded() -> void:
	if not persist:
		return
	var cf := ConfigFile.new()
	cf.load(pref_path)
	cf.set_value("ui", "mini_map", 0 if folded else 1)
	cf.save(pref_path)


func set_folded(on: bool) -> void:
	if on == folded:
		return
	folded = on
	_save_folded()
	_layout()
	queue_redraw()


## The chart's long edge: ~22 % of the shorter side on a phone (96 at least), 180 to 220 on a desktop.
static func long_edge(vp: Vector2) -> float:
	var s := minf(vp.x, vp.y)
	if s < 600.0:
		return maxf(96.0, s * 0.22)
	return clampf(s * 0.28, 180.0, 220.0)


func _blockers() -> Array:
	var out: Array = []
	var s = screen
	var cands: Array = [s.side, s.cmd_bar, s.bottom_bar, s.map_key.panel, s._sel_capsule, s._toast, s.hint]
	if s.story != null:
		cands.append(s.story.strip)
	if s.tutorial != null and s.tutorial.card != null:
		cands.append(s.tutorial.card)
	for c in cands:
		if c != null and is_instance_valid(c) and (c as Control).is_visible_in_tree():
			out.append((c as Control).get_global_rect())
	return out


## Size and place the control: top right under the top bar, left of an open side panel, hidden when it fits nowhere.
func _layout() -> void:
	var vp: Vector2 = screen._vp()
	if not _pref_read:
		_pref_read = true
		folded = _load_folded(_default_folded(vp))
	_long = long_edge(vp)
	var aspect := Geo.SIZE.y / Geo.SIZE.x
	var cw := _long if aspect <= 1.0 else _long / aspect
	var chh := cw * aspect
	if folded:
		size = Vector2(TAB_W, TAB_H + 4.0)
		chart = Rect2()
	else:
		chart = Rect2(Vector2(PAD, PAD), Vector2(cw, chh))
		size = Vector2(cw + 2.0 * PAD, chh + 2.0 * PAD + TAB_H - 2.0)
	var top: float = screen.TOP_H + 6.0
	var xs: Array = [vp.x - MARGIN - size.x]
	if screen.side.visible:
		xs = [screen.side.get_global_rect().position.x - MARGIN - size.x]
	xs.append(MARGIN)
	var blk := _blockers()
	var shown := false
	var hidden_by: bool = screen._blocked() or not screen.replay.is_empty() or screen.cover.visible
	if not hidden_by:
		for x in xs:
			if x < MARGIN - 0.5:
				continue
			var r := Rect2(Vector2(x, top), size)
			var clear := true
			for b in blk:
				if r.intersects(b):
					clear = false
					break
			if clear:
				position = r.position
				shown = true
				break
	visible = shown


func _process(_d: float) -> void:
	if screen == null or screen.overlay == null or screen.st.is_empty():
		visible = false
		return
	_frame += 1
	_layout()
	if not visible:
		return
	if folded:
		return
	if _frame % 4 == 0 or _built_sig.is_empty():
		_update_texture()
	if _frame % 6 == 0:
		refresh_marks()
		queue_redraw()
	var b := view_box()
	if b != _box:
		_box = b
		queue_redraw()


# ---------------------------------------------------------------- data ---

## The main view's rectangle in map px: the screen area under the top bar, above the command bar and left of an open
## side panel.
func view_box() -> Rect2:
	var vp: Vector2 = screen._vp()
	var right := vp.x
	if screen.side.visible:
		right = minf(right, screen.side.get_global_rect().position.x)
	var bottom: float = vp.y - screen._bar_lift()
	var a: Vector2 = screen._map_point(Vector2(0.0, screen.TOP_H))
	var z: Vector2 = screen._map_point(Vector2(right, bottom))
	return Rect2(a, z - a).intersection(Rect2(Vector2.ZERO, Geo.SIZE))


## Where the main map is centred by a tap: the middle of that rectangle.
func _view_centre_screen() -> Vector2:
	var vp: Vector2 = screen._vp()
	var right := vp.x
	if screen.side.visible:
		right = minf(right, screen.side.get_global_rect().position.x)
	return Vector2(right * 0.5, (screen.TOP_H + vp.y - screen._bar_lift()) * 0.5)


## The state is the loaded pack's (the overlay holds the other pack's state for a frame after a switch).
static func _state_fits(state: Dictionary) -> bool:
	var rs = state.get("regions", null)
	return rs is Array and (rs as Array).size() == CData.region_count()


func _owner_sig(state: Dictionary) -> PackedInt32Array:
	var o := PackedInt32Array()
	if not _state_fits(state):
		return o
	var n := CData.region_count()
	o.resize(n)
	for r in n:
		o[r] = -2 if FogView.never(r) else FogView.shown_owner(state, r)
	return o


func _update_texture() -> void:
	var state: Dictionary = screen.overlay.state
	if state.is_empty() or not _state_fits(state):
		return
	var o := _owner_sig(state)
	var want := 128
	while want < _long * 2.0 and want < 512:
		want *= 2
	var sig := [CData.pack, Geo.gen, want, o]
	if sig == _built_sig:
		return
	_built_sig = sig
	_owners = o
	_tex_long = want
	var k := float(want) / maxf(Geo.SIZE.x, Geo.SIZE.y)
	_sv.size = Vector2i(maxi(int(ceil(Geo.SIZE.x * k)), 8), maxi(int(ceil(Geo.SIZE.y * k)), 8))
	_painter.scale = Vector2(k, k)
	(_painter as Painter).k = k
	var tints: Array = []
	for r in o.size():
		var ow := int(o[r])
		if ow == -2:
			tints.append(Color(0, 0, 0, 0))
		elif ow < 0:
			tints.append(Color(0.55, 0.55, 0.52, 0.30))
		else:
			tints.append(Color(CData.faction_color(ow), TINT))
	(_painter as Painter).tints = tints
	_painter.queue_redraw()
	_sv.render_target_update_mode = SubViewport.UPDATE_ONCE
	rebuilds += 1
	queue_redraw()


## The armies, fleets and battles the player may see (the overlay's own state and the fog's own answers).
func refresh_marks() -> void:
	_marks = []
	var state: Dictionary = screen.overlay.state
	if state.is_empty() or not _state_fits(state):
		return
	var me: int = screen.f
	for a in state.get("armies", []):
		if not FogView.army_seen(state, a):
			continue
		var fa := int(a["f"])
		var ap: Vector2 = MapOverlay.cell_point(CState.cell(a))
		_marks.append({"p": ap, "k": 0, "f": fa, "id": int(a["id"]), "own": _own(state, fa, me)})
	for fl in state.get("fleets", []):
		if not FogView.fleet_seen(state, fl) or (fl["ships"] as Array).is_empty():
			continue
		var ff := int(fl["f"])
		_marks.append({"p": MapOverlay.cell_point(CFleet.cell(fl)), "k": 1, "f": ff, "id": int(fl["id"]), "own": _own(state, ff, me)})
	for b in state.get("battles", []):
		if not FogView.battle_seen(state, b):
			continue
		var p := Geo.site(int(b["r"]))
		if b.has("x"):
			p = MapOverlay.cell_point(CGrid.at(int(b["x"]), int(b["y"])))
		_marks.append({"p": p, "k": 2, "f": -1, "id": int(b["id"]), "own": 0})


func _own(state: Dictionary, g: int, me: int) -> int:
	return 1 if me >= 0 and (g == me or CState.team(state, g) == CState.team(state, me)) else 0


## What is drawn, for the tests: [[kind, id]] (kind 0 army, 1 fleet, 2 battle).
func drawn() -> Array:
	refresh_marks()
	var out: Array = []
	for m in _marks:
		out.append([int(m["k"]), int(m["id"])])
	return out


# ---------------------------------------------------------------- draw ---

func _to_chart(p: Vector2) -> Vector2:
	return chart.position + p * (chart.size.x / Geo.SIZE.x)


## The map point under local position p (clamped to the map).
func map_at(p: Vector2) -> Vector2:
	var q := (p - chart.position) / (chart.size.x / Geo.SIZE.x)
	return Vector2(clampf(q.x, 0.0, Geo.SIZE.x), clampf(q.y, 0.0, Geo.SIZE.y))


func _tab_rect() -> Rect2:
	if folded:
		return Rect2(Vector2.ZERO, Vector2(TAB_W, TAB_H + 4.0))
	return Rect2(Vector2(size.x - TAB_W, size.y - TAB_H), Vector2(TAB_W, TAB_H))


func _draw() -> void:
	var tab := _tab_rect()
	draw_rect(tab, WOOD)
	draw_rect(tab.grow(-1.0), Color(BRASS, 0.9), false, 1.0)
	var tc := tab.get_center()
	if folded:
		draw_rect(Rect2(tc + Vector2(-9, -6), Vector2(18, 12)), Color(PARCH, 0.95))
		draw_rect(Rect2(tc + Vector2(-9, -6), Vector2(18, 12)), INK, false, 1.0)
		draw_polyline(PackedVector2Array([tc + Vector2(-6, 2), tc + Vector2(-2, -2), tc + Vector2(2, 1), tc + Vector2(6, -3)]), Color(INK, 0.8), 1.2, true)
		return
	draw_line(tc + Vector2(-8, 0), tc + Vector2(8, 0), Color(BRASS, 0.95), 2.0, true)   # fold it away
	var fr := chart.grow(PAD)
	draw_rect(fr, WOOD)
	draw_rect(chart.grow(1.0), BRASS, false, 1.0)
	draw_rect(chart, SEA)
	if _sv != null and _built_sig.size() > 0:
		draw_texture_rect(_sv.get_texture(), chart, false)
	var sc := chart.size.x / Geo.SIZE.x
	var state: Dictionary = screen.overlay.state
	# a hurricane's forecast band and disc
	var cp := float(CGrid.cell_px())
	for s in CStorm.storms(state) if not state.is_empty() else []:
		var a := _to_chart(MapOverlay.storm_point(int(s["px"]), int(s["py"])))
		var rad := float(s["r"]) * cp * sc
		var b1: Array = CStorm.next_point(s, CStorm.heading_next(s))
		var pts := PackedVector2Array()
		for c in [a, _to_chart(MapOverlay.storm_point(int(b1[0]), int(b1[1])))]:
			for i in 12:
				pts.append((c as Vector2) + Vector2(cos(TAU * i / 12.0), sin(TAU * i / 12.0)) * rad)
		var hull := Geometry2D.convex_hull(pts)
		if hull.size() >= 3:
			draw_colored_polygon(hull, Color(0.95, 0.5, 0.2, 0.28))
			draw_polyline(hull, Color(0.8, 0.35, 0.12, 0.9), 1.0, true)
		draw_circle(a, maxf(rad, 2.5), Color(0.92, 0.94, 1.0, 0.7))
		draw_arc(a, maxf(rad, 2.5), 0.0, TAU, 20, Color(0.1, 0.12, 0.18, 0.9), 1.2, true)
		draw_circle(a, 1.2, INK)
	# marks: armies are squares, fleets small sails, a battle a red cross; ours have a parchment edge
	var sel_a: Array = [int(screen.sel_army)] + screen.sel_more_armies
	var sel_f: Array = [int(screen.sel_fleet)] + screen.sel_more_fleets
	for pass_own in [0, 1]:
		for m in _marks:
			if int(m["own"]) != pass_own or int(m["k"]) == 2:
				continue
			var p := _to_chart(m["p"])
			var col := CData.faction_color(int(m["f"]))
			var u := 3.0 if pass_own == 1 else 2.4
			if int(m["k"]) == 0:
				draw_rect(Rect2(p - Vector2(u + 1, u + 1), Vector2(u + 1, u + 1) * 2.0), PARCH if pass_own == 1 else INK)
				draw_rect(Rect2(p - Vector2(u, u), Vector2(u, u) * 2.0), col)
			else:
				var tri := PackedVector2Array([p + Vector2(0, -u - 1.5), p + Vector2(u + 1.5, u), p + Vector2(-u - 1.5, u)])
				draw_colored_polygon(tri, PARCH if pass_own == 1 else INK)
				var tri2 := PackedVector2Array([p + Vector2(0, -u), p + Vector2(u, u - 0.5), p + Vector2(-u, u - 0.5)])
				draw_colored_polygon(tri2, col)
			if (int(m["k"]) == 0 and int(m["id"]) in sel_a) or (int(m["k"]) == 1 and int(m["id"]) in sel_f):
				draw_arc(p, u + 4.0, 0.0, TAU, 16, Color(1, 1, 1, 0.95), 1.6, true)
				draw_arc(p, u + 5.2, 0.0, TAU, 16, INK, 1.0, true)
	for m in _marks:
		if int(m["k"]) != 2:
			continue
		var p2 := _to_chart(m["p"])
		var red := Color(0.85, 0.12, 0.1)
		draw_circle(p2, 4.4, PARCH)
		draw_line(p2 + Vector2(-3, -3), p2 + Vector2(3, 3), red, 2.0, true)
		draw_line(p2 + Vector2(-3, 3), p2 + Vector2(3, -3), red, 2.0, true)
	# the main view's rectangle
	var bx := Rect2(_to_chart(_box.position), _box.size * sc)
	if bx.size.x > 1.0 and bx.size.y > 1.0:
		draw_rect(bx, Color(INK, 0.9), false, 2.4)
		draw_rect(bx, Color(1, 0.97, 0.85, 0.95), false, 1.2)


# --------------------------------------------------------------- input ---

func _gui_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or e is InputEventScreenDrag:
		accept_event()   # (the emulated mouse events carry the tap and the drag)
		return
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		accept_event()
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if _tab_rect().has_point(mb.position):
				_drag = false
				return
			if chart.has_point(mb.position):
				_drag = true
				centre_on(map_at(mb.position))
		else:
			if not _drag and _tab_rect().has_point(mb.position):
				set_folded(not folded)
			_drag = false
	elif e is InputEventMouseMotion:
		accept_event()
		if _drag and ((e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			centre_on(map_at((e as InputEventMouseMotion).position))


## Centre the main map on a map point now (no easing: a drag must follow the finger).
func centre_on(p: Vector2) -> void:
	screen.offset = _view_centre_screen() - p * screen.zoom
	screen._clamp_view()
	_box = view_box()
	queue_redraw()
