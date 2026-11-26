extends Control
## Static top-down picture of a settlement's battle map as it stands (the
## region panel's "View battle map"): the same generator as the battle
## (sim/terrain.gd + sim/mapgen.gd from CBattle.city_preview_terrain), drawn
## once: the ground (palette, height shading, woods, fields, streets) as a
## small image at 2 m a pixel, then buildings, walls, towers, gates, the
## plaza and the attackers' approach as shapes on top. View only; cached per
## map (seed, level, walls, buildings, ground).
## A river crossing (for_crossing; the battle scenario's "river" key): the
## crossing's own field map (sim/mapgen.gd river_geom) the same way: ground,
## woods, the river, the ford's shallows or the bridge, and the attackers'
## way over it.

const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const GroundPalette := preload("res://game/ground_palette.gd")
const CityDraw := preload("res://game/city_draw.gd")
const CityLayer := preload("res://game/city_layer.gd")
const FORD := Color(0.55, 0.63, 0.58)
const SEA := Color(0.20, 0.38, 0.52)
const DITCH := Color(0.30, 0.24, 0.17)


static var _cache := {}
const CACHE_MAX := 8   # the last 8 previews are kept (each holds a texture of about 0.7 MB)


## Store `out` under `key`, dropping the oldest entries beyond CACHE_MAX (a Dictionary keeps insertion order).
static func _keep(key: String, out: Dictionary) -> void:
	_cache.erase(key)
	_cache[key] = out
	while _cache.size() > CACHE_MAX:
		_cache.erase(_cache.keys()[0])

var data: Dictionary = {}   # {"tex", "crop": Rect2 (m), "lay", "pal"}


## Build (or fetch) the preview data for terrain dictionary `terr` (with
## "city", defenders at the top).
static func make(terr: Dictionary) -> Dictionary:
	var key := str(terr)
	if _cache.has(key):
		return _cache[key]
	var c: Dictionary = terr["city"]
	var fs := MapGen.city_field(c, 300, 110)
	var t := Terrain.build(terr, 0, fs.x * 1024, fs.y * 1024)
	var f := MapGen.build(terr, 0, fs.x, fs.y, t)
	var lay: Dictionary = f["city"]
	var pal := GroundPalette.get_palette(int(terr.get("ground", 0)))
	var rmax: int = int(lay["r0"]) * 112 / 100
	var cx: int = lay["cx"]
	var cy: int = lay["cy"]
	var half := rmax + 55
	var x0 := clampi(cx - half, 0, fs.x)
	var x1 := clampi(cx + half, 0, fs.x)
	var y0 := clampi(cy - rmax - 35, 0, fs.y)
	var y1 := clampi(int(lay["att_y"]) + 25, 0, fs.y)
	var crop := Rect2(x0, y0, x1 - x0, y1 - y0)
	# Ground at 2 m a pixel.
	var img := _ground(t, f, pal, x0, y0, x1, y1)
	var out := {"tex": ImageTexture.create_from_image(img), "crop": crop, "lay": lay, "pal": pal,
		"houses": (lay["buildings"] as Array).size()}
	_keep(key, out)
	return out


## Preview data of a river crossing's field map: terrain dictionary `terr`
## (kind, seed, forest, ground) with the scenario's `river` key, on a field
## w_m x h_m (the campaign's field battle: 560 x 560 or wider), cropped to
## the river and RIV_VIEW m either side of it.
const RIV_VIEW := 130

static func make_crossing(terr: Dictionary, river: Dictionary, w_m: int = 560, h_m: int = 560) -> Dictionary:
	var t2 := terr.duplicate()
	t2["river"] = river
	var key := str(t2) + "|%d|%d" % [w_m, h_m]
	if _cache.has(key):
		return _cache[key]
	var t := Terrain.build(t2, 0, w_m * 1024, h_m * 1024)
	var f := MapGen.build(t2, 0, w_m, h_m, t)
	var rl: Dictionary = f["river"]
	var g: Dictionary = rl["geom"]
	var cy := MapGen.river_cy(g, w_m / 2) / 100
	var y0 := clampi(cy - RIV_VIEW, 0, h_m) & ~1
	var y1 := clampi(cy + RIV_VIEW, 0, h_m) & ~1
	var crop := Rect2(0, y0, w_m, y1 - y0)
	var pal := GroundPalette.get_palette(int(terr.get("ground", 0)))
	var img := _ground(t, f, pal, 0, y0, w_m, y1)
	var out := {"tex": ImageTexture.create_from_image(img), "crop": crop, "river": rl, "pal": pal,
		"field": Vector2i(w_m, h_m)}
	_keep(key, out)
	return out


## Ground at 2 m a pixel over [x0, x1) x [y0, y1) (m): palette and height
## shading, woods, fields and streets, the sea, a ditch, a river and its ford.
static func _ground(t: Dictionary, f: Dictionary, pal: Dictionary, x0: int, y0: int, x1: int, y1: int) -> Image:
	var iw := (x1 - x0) / 2
	var ih := (y1 - y0) / 2
	var img := Image.create(maxi(iw, 1), maxi(ih, 1), false, Image.FORMAT_RGB8)
	var h: PackedInt32Array = t["h"]
	var nx: int = t["nx"]
	var ny: int = t["ny"]
	var on := int(t["on"]) != 0
	var hmax := 1
	var hmin := 1 << 30
	for v in h:
		hmax = maxi(hmax, v)
		hmin = mini(hmin, v)
	var veg: PackedByteArray = f["veg"]
	var vw: int = f["vw"]
	var obs: PackedByteArray = f["obs"]
	var ow: int = f["ow"]
	var rvg: PackedByteArray = f.get("rv", PackedByteArray())
	var base: Color = pal["base"]
	var lo: Color = pal["low"]
	var hi: Color = pal["high"]
	var tree: Color = (pal["trees"] as Array)[0]
	var street := base.lerp(Color(0.86, 0.80, 0.68), 0.55)
	var field_c := base.lerp(Color(0.85, 0.74, 0.40), 0.55)
	# Patches of lusher / drier ground, as on the battle map's ground.
	var nz := FastNoiseLite.new()
	nz.seed = 7
	nz.frequency = 1.0 / 55.0
	var lush: Vector3 = pal["lush"]
	var dry: Vector3 = pal["dry"]
	for j in ih:
		var my := y0 + j * 2 + 1
		for i in iw:
			var mx := x0 + i * 2 + 1
			var pv := nz.get_noise_2d(mx, my) * 1.6 * 0.85
			var dv := lush if pv > 0.0 else dry
			var col := base
			if on:
				var ni := mini(mx / 4, nx - 2)
				var nj := mini(my / 4, ny - 2)
				var hv := h[nj * nx + ni]
				var gx := h[nj * nx + ni + 1] - hv
				var gy := h[(nj + 1) * nx + ni] - hv
				var e := clampf(float(hv - hmin) / float(maxi(hmax - hmin, 2048)) * 2.0 - 1.0, -1.0, 1.0)
				col = base.lerp(lo, -e) if e < 0.0 else base.lerp(hi, e)
				# Light from the upper left (grade of 4 m cells, metres x 1024).
				var sh := clampf(-(gx + gy) / 1024.0 * 0.11, -0.22, 0.22)
				col = col * (1.0 + sh)
			col = Color(col.r + dv.x * absf(pv), col.g + dv.y * absf(pv), col.b + dv.z * absf(pv))
			var vb: int = veg[mini(my / 4, (veg.size() / vw) - 1) * vw + mini(mx / 4, vw - 1)]
			if (vb & MapGen.V_FIELD) != 0:
				col = field_c
			if (vb & MapGen.V_URBAN) != 0:
				col = col.lerp(street, 0.6)
			if (vb & MapGen.V_PLAZA) != 0:
				col = street.lightened(0.12)
			var d := vb & MapGen.V_DENS
			if d > 0:
				col = col.lerp(tree, 0.3 + 0.17 * d)
			if (vb & MapGen.V_WATER) != 0:
				col = SEA
			elif (vb & MapGen.V_DITCH) != 0:
				col = DITCH
			if ow > 0:
				var c: int = (my / 2) * ow + mx / 2
				var k: int = obs[c]
				if k == MapGen.C_BUILDING:
					col = col.darkened(0.25)  # under the roofs (shapes drawn on top)
				if not rvg.is_empty():
					var rk: int = rvg[c]
					if rk == MapGen.R_WATER or rk == MapGen.R_BRIDGE:
						col = SEA
					elif rk == MapGen.R_FORD:
						col = FORD
					elif col == SEA:
						col = base  # (the 4 m water bit spills past the bank)
			img.set_pixel(i, j, Color(col.r, col.g, col.b))
	return img


## A preview control for a river crossing (make_crossing), `width` logical
## px wide.
static func for_crossing(terr: Dictionary, river: Dictionary, width: float, w_m: int = 560, h_m: int = 560) -> Control:
	var c := new()
	c.data = make_crossing(terr, river, w_m, h_m)
	var crop: Rect2 = c.data["crop"]
	c.custom_minimum_size = Vector2(width, width * crop.size.y / maxf(crop.size.x, 1.0))
	c.mouse_filter = Control.MOUSE_FILTER_PASS
	return c


## A preview control for settlement r of state st, `width` logical px wide.
static func for_region(st: Dictionary, r: int, width: float) -> Control:
	var c := new()
	c.data = make(CBattle.city_preview_terrain(st, r))
	var crop: Rect2 = c.data["crop"]
	c.custom_minimum_size = Vector2(width, width * crop.size.y / maxf(crop.size.x, 1.0))
	c.mouse_filter = Control.MOUSE_FILTER_PASS
	return c


func _draw() -> void:
	if data.is_empty():
		return
	var crop: Rect2 = data["crop"]
	var sc := size.x / crop.size.x
	var o := -crop.position * sc
	draw_texture_rect(data["tex"], Rect2(Vector2.ZERO, size), false)
	if data.has("river"):
		_draw_crossing(sc, o)
		return
	var lay: Dictionary = data["lay"]
	var m := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * sc
	# Houses, shrine, walls, towers, citadel, harbour, gates and banners.
	CityDraw.draw_static(self, lay, sc, o, sc >= 2.5, true)
	# The main gate in red (the dialog's text refers to it).
	if int(lay["walls"]) > 0 and not (lay["gates"] as Array).is_empty():
		var g0d: Dictionary = lay["gates"][0]
		var gc: Vector2 = m.call(g0d["x"], g0d["y"])
		var ang := float(int(g0d["dir"])) / 1024.0 * TAU
		var along := Vector2(-sin(ang), cos(ang)) * float(int(g0d.get("hw", MapGen.GATE_HW))) * sc
		var out := Vector2(cos(ang), sin(ang)) * (float(lay["t"]) * 0.5 * sc + 1.0)
		draw_colored_polygon(PackedVector2Array([gc - along - out, gc + along - out, gc + along + out, gc - along + out]),
			Color(0.85, 0.30, 0.15))
	# The attackers' approach: an arrow from their deployment to the main gate.
	var ax: Vector2 = m.call(lay["att_x"], lay["att_y"])
	var tgt: Vector2 = m.call(lay["att_x"], int(lay["cy"]) + int(lay["r0"]) * 112 / 100 + 6)
	if not (lay["gates"] as Array).is_empty():
		var g0: Dictionary = lay["gates"][0]
		tgt = m.call(g0["ox"], g0["oy"])
	var dv := tgt - ax
	if dv.length() > 20.0:
		var u := dv.normalized()
		var tip := tgt - u * 6.0
		draw_line(ax, tip - u * 10.0, Color(0, 0, 0, 0.5), 6.0, true)
		draw_line(ax, tip - u * 10.0, Color(1.0, 0.85, 0.35, 0.95), 3.5, true)
		var nrm := Vector2(-u.y, u.x)
		draw_colored_polygon(PackedVector2Array([tip, tip - u * 13.0 + nrm * 7.0, tip - u * 13.0 - nrm * 7.0]),
			Color(1.0, 0.85, 0.35, 0.95))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6), false, 1.0)



## A crossing: the bridge, and the attackers' way from their bank over the
## crossing (the far bank's holder at the top of the preview when it is
## sim side 1; the map is drawn as the battle sees it).
func _draw_crossing(sc: float, o: Vector2) -> void:
	var rl: Dictionary = data["river"]
	if int(rl["kind"]) == 1:
		CityLayer.draw_bridge(self, rl, sc, o)
	var hold := int(rl["bank"])
	var near: Array = rl["mouth"][1 - hold]
	var far: Array = rl["mouth"][hold]
	var dir := 1.0 if hold == 1 else -1.0  # the attackers' side along y (down when the holder is at the top)
	var from := o + Vector2(float(int(near[0])), float(int(near[1])) + dir * 60.0) * sc
	var tip := o + Vector2(float(int(far[0])), float(int(far[1])) - dir * 14.0) * sc
	var dv := tip - from
	if dv.length() > 20.0:
		var u := dv.normalized()
		draw_line(from, tip - u * 10.0, Color(0, 0, 0, 0.5), 6.0, true)
		draw_line(from, tip - u * 10.0, Color(1.0, 0.85, 0.35, 0.95), 3.5, true)
		var nrm := Vector2(-u.y, u.x)
		draw_colored_polygon(PackedVector2Array([tip, tip - u * 13.0 + nrm * 7.0, tip - u * 13.0 - nrm * 7.0]),
			Color(1.0, 0.85, 0.35, 0.95))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6), false, 1.0)
