extends Node2D
## The ferry crossings drawn on the map itself (view only; ferries.gd is the data and the lookups): a landing stage at
## each end (the kit piece p_ferry_stage, its jetty out along the lane, the hut and the awning in the colour of the
## region at that end), a ferry (ship_ferry: a broad barge, 8 headings, bobbing on the swell with a short wake) plying
## the lane slowly back and forth, in the colour of the region it left, and an army that stands on a crossing's water
## cell aboard a ferry there (the idle ferry of that crossing is not drawn then; during a replay the ferry travels with
## the army). A child of the campaign screen's `world`, over the towns and under the fog and the overlay (the banners).
## The map-table style draws the painted sprites (the small atlas on Graphics Low and below a zoom); the chart (relief)
## style draws the same things as small ink shapes. Redrawn 10 times a second while a crossing is on screen, every
## frame during a replay.

const Ferries := preload("res://game/campaign/ferries.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
const Atlas := preload("res://game/minis_atlas.gd")
const Quality := preload("res://game/quality.gd")
const SHADER := preload("res://game/campaign/minis.gdshader")
const MapLook := preload("res://game/campaign/map_look.gd")
const SeaWaves := preload("res://game/campaign/sea_waves.gd")

const MIN_ZOOM := 0.3
const BIG_PX_M := 2.0       # screen px a metre from which the big atlas is used (as the towns)
const STAGE_PXM := 1.45     # world px a metre of the stage (the towns' is 1.2: the jetty reads a little larger)
const FERRY_PXM := 1.25     # world px a metre of the ferry at zoom 1 and above
const STAGE_FWD := 0.34     # the stage's anchor, this many cells from the landing cell's centre toward the water
const REDRAW_DT := 0.1

var overlay: Node2D
var _shades := {}
var _mats := {}
var _acc := 0.0
var _key: Array = []
var on := false
## Test probe: what the last draw put where. {ferries: [entries of Ferries.ferries + "k" (sprite or shape)], stages: [[cross, side, cell, yaw, colour]], sprites: bool}
var last := {}


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	z_index = 0
	for nm in (["small"] if Quality.is_low() else ["small", "big"]):
		_shades[nm] = load("res://assets/minis/atlas_%s_shade.png" % nm)
		_mat(nm)


func _mat(name_set: String) -> ShaderMaterial:
	if _mats.has(name_set):
		return _mats[name_set]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("mask", load("res://assets/minis/atlas_%s_mask.png" % name_set))
	MapLook.apply(m)
	_mats[name_set] = m
	return m


func _process(delta: float) -> void:
	if overlay == null or not Ferries.has_any():
		if visible:
			visible = false
		return
	var st: Dictionary = overlay.state
	var z: float = overlay.zoom
	on = not st.is_empty() and CState.grid_on(st) and z >= MIN_ZOOM and (st.get("regions", []) as Array).size() == CData.region_count() and _in_view()
	if visible != on:
		visible = on
		queue_redraw()
	if not on:
		return
	_acc += delta
	var replay := not (overlay.get("replay_pos") as Dictionary).is_empty()
	var k := [snappedf(z, 0.01), overlay.get("_epoch"), MapView.table_on() and MapView.terrain_view, Quality.is_low()]
	if replay or _acc >= REDRAW_DT or k != _key:
		_acc = 0.0
		_key = k
		queue_redraw()


## A crossing is within the view (map px, grown by the lane's own margin).
func _in_view() -> bool:
	var mv: Node = MapView.instance
	if mv == null or not is_instance_valid(mv):
		return true
	var vr: Rect2 = (mv.get("view_rect") as Rect2).grow(80.0)
	if vr.size.x <= 0.0:
		return true
	for e in Ferries.list():
		var bb := Rect2((e["poly"] as PackedVector2Array)[0], Vector2.ZERO)
		for p in e["poly"]:
			bb = bb.expand(p)
		if vr.intersects(bb.grow(30.0)):
			return true
	return false


func _fcol(f: int) -> Color:
	return CData.faction_color(f)


func _draw() -> void:
	last = {}
	if overlay == null or not Ferries.has_any():
		return
	var st: Dictionary = overlay.state
	if st.is_empty() or not CState.grid_on(st) or (st.get("regions", []) as Array).size() != CData.region_count():
		return
	var z: float = overlay.zoom
	var sprites := MapView.table_on() and MapView.terrain_view
	var v := "small" if (Quality.is_low() or TownPlan.K * z < BIG_PX_M) else "big"
	var table: Dictionary = Atlas.SETS[v]
	var shade: Texture2D = _shades.get(v)
	if shade == null:
		shade = load("res://assets/minis/atlas_%s_shade.png" % v)
		_shades[v] = shade
	if sprites:
		material = _mat(v)
	else:
		material = null
	var stages: Array = []
	var ferries: Array = Ferries.ferries(st, overlay.get("replay_pos"), func(a): return FogView.army_seen(st, a), Ferries.clock())
	var boost := maxf(1.0, 0.5 / maxf(z, 0.05))
	var tt: float = SeaWaves.t if SeaWaves.t > 0.0 else Ferries.clock()
	# the stages
	var px := float(CGrid.cell_px())
	for i in Ferries.list().size():
		var e: Dictionary = Ferries.list()[i]
		var poly: PackedVector2Array = e["poly"]
		for side in 2:
			var cell: int = e["a" if side == 0 else "b"]
			var c0 := Vector2((CGrid.cx(cell) + 0.5) * px, (CGrid.cy(cell) + 0.5) * px)
			var to := poly[1] - poly[0] if side == 0 else poly[poly.size() - 2] - poly[poly.size() - 1]
			var d := to.normalized()
			var yaw := TownPlan.yaw_facing(d)
			var col := _fcol(Ferries.side_owner(st, i, side))
			var at := c0 + d * px * STAGE_FWD
			stages.append([i, side, cell, yaw, col])
			if sprites:
				_blit(table, shade, "p_ferry_stage__y%d" % yaw, at, STAGE_PXM, col)
			else:
				Ferries.draw_stage(self, at, d, STAGE_PXM, col)
	# the ferries (north to south)
	ferries.sort_custom(func(a, b): return (a["p"] as Vector2).y < (b["p"] as Vector2).y)
	for f in ferries:
		var pxm := FERRY_PXM * boost
		var p: Vector2 = f["p"]
		var col := _fcol(int(f["faction"]))
		var d: Vector2 = f["dir"]
		var amp := clampf(SeaWaves.amp(p), 0.25, 1.0)
		var bob := 0.0 if Quality.is_low() else SeaWaves.height(p, tt) * amp * 1.6 * pxm * 3.0
		_wake(p, d, pxm, bool(f["moving"]), Quality.is_low())
		if sprites:
			_blit(table, shade, "ship_ferry__h%d" % Ferries.heading(d), p + Vector2(0, bob), pxm, col)
		else:
			Ferries.draw_barge(self, p + Vector2(0, bob * 0.5), d, pxm, col)
	last = {"ferries": ferries, "stages": stages, "sprites": sprites, "atlas": v}


func _blit(table: Dictionary, shade: Texture2D, nm: String, at: Vector2, pxm: float, col: Color) -> void:
	if not table.has(nm):
		return
	var e: Array = table[nm]
	var k := pxm / float(e[6])
	var dst := Rect2(at - Vector2(float(e[4]), float(e[5])) * k, Vector2(float(e[2]), float(e[3])) * k)
	draw_texture_rect_region(shade, dst, Rect2(float(e[0]), float(e[1]), float(e[2]), float(e[3])), col)


## A soft contact shadow and, when under way, a short wake (the ships' look, in world px).
func _wake(p: Vector2, d: Vector2, pxm: float, moving: bool, low: bool) -> void:
	var pts := PackedVector2Array()
	for j in 16:
		var t := TAU * float(j) / 16.0
		pts.append(p + Vector2(2.0, 2.5) * pxm + Vector2(cos(t) * 12.0, sin(t) * 6.0) * pxm)
	draw_colored_polygon(pts, Color(0.03, 0.10, 0.20, 0.18))
	if moving and not low:
		var back := -d
		var nrm := Vector2(-d.y, d.x)
		for side in [-1.0, 1.0]:
			var pl := PackedVector2Array()
			for s in 6:
				var dd := (11.0 + float(s) * 4.0) * pxm
				var sp: float = (3.5 + float(s) * 2.0) * pxm * side
				pl.append(p + back * dd + nrm * sp)
			draw_polyline(pl, Color(1, 1, 1, 0.45), maxf(1.0, 1.1 * pxm), true)
