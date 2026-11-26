extends Node3D
## 3D figures, the pilot (2026-11-19; docs/design/art_pipeline.md "3D figures: the pilot"; the owner: "I also may want to commit to just all 3d
## models now that your modeling is so much better ... full 3d may look better", "Yeah let's try it out"). A unit type's men drawn as real
## low-poly figures in place of their cards: a MultiMesh per unit and LOD (one draw call each), one rigid transform per bone and action
## frame in a small half-float texture (tools/sprites/export_fig3d.py, figures3d_res.gd -> assets/figures3d/west.res), no skinning.
## View only: it reads the soldier layer's CPU-fed buffer (the men's positions, facing, state, flags, palette and index the card shader reads)
## and writes nothing to the sim; nothing here is hashed. On by default since 2026-11-22 (`--soldiers=cards` / `?soldiers=cards` or the Figures setting "Cards" keep the cards; `--soldiers=model` forces them on), in the 3D view
## where the vertex stage reads a texture (vtf_ok: the compatible path keeps the cards). The units
## whose sprite set the pack holds (today: the musketeers set, sim rows with `sprite_set` 16) draw as models, every other man keeps his card;
## the cards of the models' sets are hidden by `fig_hide` in the card shader (soldiers3d.gdshaderinc), the ghost too.
## LOD by the zoom as the plants (set_zoom from View3D.sync_camera): the hero figure when a man is over HERO_PX pixels tall on screen, the
## far one under FAR_PX, the mid one between (the kit's figures, tools/sprites/fig3d_kit.py: about 1,300 / 550 / 120 triangles).
## Shadows: off by default (`--figures-shadow=1`, or `shadow_on`): the lamp's shadow of a card is the card's, not the model's, so the model men
## cast none unless asked.

const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const SideView := preload("res://game/side_view.gd")
const BoardView := preload("res://game/board_view.gd")
const SoldierLayer := preload("res://game/soldier_layer.gd")
const Quality := preload("res://game/quality.gd")
const UT := preload("res://sim/unit_types.gd")
const SHADER := preload("res://game/figures3d.gdshader")
const STENCIL_LINE := "stencil_mode write, compare_always, 1;"
const PATH := "res://assets/figures3d/west.res"

## A man's height on screen (px) under which the far figure draws, and the band either side that holds the tier (no flicker).
const FAR_PX := 26.0
## ... and (a pack with three details: the kit's figures) over which the hero figure draws, the mid one between.
const HERO_PX := 56.0
const HYST := 0.08
## ... and the height under which the last tier draws (2026-11-26): a man this small shows only his legs, body and head as three bands of crossed
## cards (12 triangles), the far figure's height and colours; the same hysteresis band.
const TINY_PX := 7.5
## The cards' colours are this much darker than the far figure's mean (a far figure's hat, line and legs are dark, a card is one flat tone).
const TINY_DARK := 0.12
## The last tier's cards' width: the band's silhouette area over its height, times this; its shade gain (the far figure's shaded sides and ink, the mean of both), and how far under the ground a foot may reach.
const GHOST_SAME_MESH := false   # (true: the ghost draws the men's own mesh at every tier: no fringe, but the hero / mid mesh twice, +51 % primitives at the near zoom)
const GHOST_INSET := 0.02   # (m: the far mesh the ghost draws under a nearer tier is drawn this far inside along its normals)
const TINY_COVER := 0.8
const TINY_GAINS := {"atlatl": 0.81, "boarding_grenadiers": 0.88, "buccaneers": 0.69, "camel": 0.66, "camel_archer": 0.68, "canoe_raiders": 0.74, "colonial_militia": 0.81, "coureurs": 0.46, "cutlass": 0.89, "dragoons": 0.65, "elephant": 0.373, "equites": 0.79, "gastraphetes": 1.02, "grenadiers": 0.91, "holcan": 1.16, "hoplites": 0.9, "lancers": 0.8, "marines": 0.96, "maroons": 0.42, "mortar": 1.25, "mounted_arquebusiers": 1.0, "musketeers": 1.02, "native_bowmen": 0.77, "native_warriors": 0.58, "naval_gun": 1.23, "pistoleers": 0.63, "rodeleros": 1.0, "torch_raiders": 1.3, "triarii": 0.82, "w_pikemen": 1.07, "w_slingers": 0.69}
const TINY_GAIN := 0.8   # (the median of TINY_GAINS: the keys with no row of their own)
static var tiny_gain_force := -1.0   # (a calibration run's switch: as --tiny-gain=X, one gain for every key)
const TINY_SINK := 0.06
## The tiny figure's bands: the fractions of the figure's height where the legs end and the head begins.
const TINY_CUTS := [0.30, 0.77]
## A mounted key's last tier (tiny_arrays): the saddle is where this share of the owner-coloured surface lies below.
const TINY_SADDLE_SHARE := 0.08
## The owner-coloured surface of a band under the head counts this many times against another look in choosing the band's colour (the rodeleros' cuirass over a red coat).
const TINY_COAT_BIAS := 2.0
## The miniature look's outline: this many pixels wide on a 720 px high screen (it scales with the screen).
const OL_PX := 1.0
## A standing man is this tall (m of ground across the screen's height units: the figure is 1.97 m, seen at the 40 degree elevation).
const MAN_SCREEN_M := 1.5
## A melee twin's kind, as the cards' (sprite_ob.gd _collect: every melee set is kind 3).
const TWIN_KIND := 3
## Set ids the hide mask holds (fig_hide in soldiers3d.gdshaderinc: 4 lanes of 24 bits).
const HIDE_MAX := 96

static var force_off := false     # (a test's switch)
static var force_on := false      # (a test's switch: as --soldiers=model)
static var force_tier := -1       # (a test's switch: as --figures-tier=N)
static var force_tiny := -1       # (a test's switch: as --figures-tiny=1 / 0: the last tier always, while the far figure shows / never)
static var force_mini := -1       # (a test's switch: as --figures-look=mini (1) or none (0))
static var _ol_shader: Shader
static var _tiny_shader: Shader
static var _ghost_shader: Shader
static var _ghost_shader_2s: Shader
static var _pack: ArrayMesh
static var _meta := {}

var view
var sl
var mats: Dictionary = {}         # unit key -> ShaderMaterial
var mmis: Dictionary = {}         # unit key -> [MultiMeshInstance3D of each detail, near to far]
var runs: Dictionary = {}         # unit key -> PackedInt32Array [first man, count, ...]
var counts: Dictionary = {}       # unit key -> instances
var ols: Dictionary = {}          # unit key -> the outline's ShaderMaterial (the miniature look; the next pass of the key's material at the mid and far details)
var ghosts: Dictionary = {}       # unit key -> the ghost's MultiMeshInstance3D (the far figure's MultiMesh again, the ghost pass; none without the cards' ghost)
var ghost_mats: Dictionary = {}   # unit key -> the ghost's ShaderMaterial
var engine_keys: Dictionary = {}  # unit key -> true: its figures are an engine's (artillery: the instances come after the men)
var sets: Dictionary = {}         # unit key -> [base set id, melee set id]
var tier := 0                     # the detail showing (0 the nearest)
var tinies: Dictionary = {}       # unit key -> the last tier's MultiMeshInstance3D (crossed cards, 12 triangles a man; shown only while `tiny`)
var tiny_mats: Dictionary = {}    # unit key -> its ShaderMaterial (the key's, the cards drawn on both faces)
var tiny := false                 # the last tier showing (a man under TINY_PX; `tier` stays the far one)
var tiers := 2                    # details in the pack (2: near, far; 3: hero, mid, far)
var far: bool:                    # the farthest tier showing
	get:
		return tier == tiers - 1
var men := 0                      # instances in all (one tier draws them)
var fill_us := 0                  # microseconds the last update took (benchmarks)
var shadow_on := false
var ghost_k := 0.35               # the ghost's strength (View3D.GHOST_K, faded by the zoom)
var _last := {}                   # unit key -> the buffer of the last tick (assigned again when the tier changes)
var _cam_size := 100.0
var _vp_h := 720.0


## The figures are the default (2026-11-22): off for `force_off`, `--soldiers=cards` / `?soldiers=cards` and the saved Figures setting "cards";
## `--soldiers=model` / `?soldiers=model` and `force_on` force them on over the saved setting.
static func wanted() -> bool:
	if force_off:
		return false
	if force_on:
		return true
	var args := SoldierLayer._launch_args()
	for a in args:
		if str(a) == "--soldiers=model":
			return true
	for a in args:
		if str(a) == "--soldiers=cards":
			return false
	return load_pref() != "cards"


const SETTINGS := "user://settings.cfg"


## The remembered Figures choice: "model" (3D figures, the default) or "cards".
static func load_pref() -> String:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS) != OK:
		return "model"
	return "cards" if str(cf.get_value("video", "figures", "model")) == "cards" else "model"


static func save_pref(v: String) -> void:
	var cf := ConfigFile.new()
	cf.load(SETTINGS)
	cf.set_value("video", "figures", v)
	cf.save(SETTINGS)


## `--figures-look=mini` / `?figures_look=mini` (a prototype, 2026-11-20): the painted miniature's brush (two tones, a highlight from above) and a thin dark
## line round each figure at the mid and far details.
static func look_mini() -> bool:
	if force_mini >= 0:
		return force_mini == 1
	for a in SoldierLayer._launch_args():
		if str(a) in ["--figures-look=mini", "--figures_look=mini"]:
			return true
	return false


## The outline's shader: this file's own code with the front faces culled and FIG_OUTLINE defined (the hull pushed out, a flat dark paint).
static func outline_shader() -> Shader:
	if _ol_shader == null:
		_ol_shader = Shader.new()
		_ol_shader.code = SHADER.code.replace("cull_back, world_vertex_coords;", "cull_front, world_vertex_coords;\n#define FIG_OUTLINE").replace(STENCIL_LINE, "")
	return _ol_shader


## The last tier's shader: this file's code again with the faces not culled (a card is seen from either side).
static func tiny_shader() -> Shader:
	if _tiny_shader == null:
		_tiny_shader = Shader.new()
		_tiny_shader.code = SHADER.code.replace("cull_back, world_vertex_coords;", "cull_disabled, world_vertex_coords;\n#define FIG_TINY")
	return _tiny_shader


## The last tier's shade gain of a key (TINY_GAINS: measured per key by tests/tiny_switch_shot.gd so the patch's mean luminance is the far figure's).
static func tiny_gain_of(key: String) -> float:
	if tiny_gain_force >= 0.0:
		return tiny_gain_force
	for a in SoldierLayer._launch_args():
		if str(a).begins_with("--tiny-gain="):
			return float(str(a).get_slice("=", 1))
	return float(TINY_GAINS.get(key, TINY_GAIN))


## `--figures-tiny=0` / `1` (or `force_tiny`): the last tier never / always (while the far figure shows); -1 by the man's height.
static func tiny_wanted() -> int:
	if force_tiny >= 0:
		return force_tiny
	for a in SoldierLayer._launch_args():
		var t := str(a)
		if t == "--figures-tiny=0" or t == "--figures_tiny=0":
			return 0
		if t == "--figures-tiny=1" or t == "--figures_tiny=1":
			return 1
	return -1


## Whether a key's men ride (the unit table's "mount": a horse, a camel, an elephant; 0 on foot): the last tier's top band is then the rider.
static func tiny_mounted(key: String) -> bool:
	var ty := UT.index_of(key)
	return ty >= 0 and UT.stat(ty, "mount") in [UT.MOUNT_HORSE, UT.MOUNT_CAMEL, UT.MOUNT_ELEPHANT]


## The last tier's mesh out of a far figure's arrays (2026-11-26): the figure cut into three bands by height (legs, body, head), each a crossed pair of
## cards (two quads in planes through the band's centre, 12 triangles in all) of the look most of the band's surface has (colour class, colour, paint),
## carried by that look's most common slot (a bone), its width the spread of the band's vertices, the bands meeting so the height is the far figure's.
## The variety's groups other than the plain one are left out (a beard or a plume is not seen at this size).
static func tiny_arrays(src: Array, mounted := false) -> Array:
	var v: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var ix: PackedInt32Array = src[Mesh.ARRAY_INDEX]
	var col: PackedColorArray = src[Mesh.ARRAY_COLOR]
	var c0: PackedFloat32Array = src[Mesh.ARRAY_CUSTOM0]
	var use := PackedByteArray()
	use.resize(v.size())
	var top := 0.0
	var zlo := 0.0
	for i in v.size():
		var w := int(c0[i * 4 + 3] + 0.5)
		var grp := (w >> 2) & 7
		if w < 64 and (grp == 0 or grp == 4):
			use[i] = 1
		# (the height is the far figure's bounding height, every vertex: a plume, a weapon's tip, an engine's barrel; its foot at most 6 cm under the ground)
		top = maxf(top, v[i].z)
		zlo = minf(zlo, v[i].z)
	zlo = maxf(zlo, -TINY_SINK)
	var cuts: Array = TINY_CUTS
	var saddle := 0.0
	var rider_span := 0.0   # (the coat's height: the owner-coloured surface between its 5th and 95th percentile, the pennant and the lance's tip left out)
	if mounted:
		# (a mounted key, 2026-11-26: the top band is the rider, from the saddle up; the saddle is the height under which only 8 % of the surface that takes
		# the owner's colour lies, the horse's coat and its trappings being fixed colours; the two lower bands, the horse's legs and body, split it in half)
		var cz_a: Array = []
		var tot := 0.0
		for t in range(0, ix.size() - 2, 3):
			if use[ix[t]] == 0 or use[ix[t + 1]] == 0 or use[ix[t + 2]] == 0 or int(c0[ix[t] * 4 + 1] + 0.5) == 0:
				continue
			var ar0 := (v[ix[t + 1]] - v[ix[t]]).cross(v[ix[t + 2]] - v[ix[t]]).length() * 0.5
			cz_a.append([(v[ix[t]].z + v[ix[t + 1]].z + v[ix[t + 2]].z) / 3.0, ar0])
			tot += ar0
		if tot > 0.0:
			cz_a.sort_custom(func(a, b): return a[0] < b[0])
			var acc := 0.0
			for e in cz_a:
				acc += float(e[1])
				if acc >= tot * TINY_SADDLE_SHARE:
					saddle = float(e[0])
					break
			acc = 0.0
			var z95 := saddle
			for e in cz_a:
				acc += float(e[1])
				if acc <= tot * 0.95:
					z95 = float(e[0])
			rider_span = maxf(z95 - saddle, 0.2)
			saddle = clampf((saddle - zlo) / (top - zlo), 0.3, 0.7)
			cuts = [saddle * 0.5, saddle]
		else:
			mounted = false
	var nb: int = cuts.size() + 1
	var bounds: Array = [zlo]
	for c in cuts:
		bounds.append(zlo + float(c) * (top - zlo))
	bounds.append(top)
	var st: Array = []    # per band: [area, sum x, sum y, sum xx, sum yy, area seen from the front (x-z), from the side (y-z)]
	var looks: Array = []     # per band: look key -> [area, class, colour, paint word]
	var slots: Array = []     # per band: look key * 128 + slot -> area
	for b in nb:
		st.append([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	for b in nb * 2:
		looks.append({})
		slots.append({})
	for t in range(0, ix.size() - 2, 3):
		var a := ix[t]
		var bb := ix[t + 1]
		var cc := ix[t + 2]
		if use[a] == 0 or use[bb] == 0 or use[cc] == 0:
			continue
		var ar := (v[bb] - v[a]).cross(v[cc] - v[a]).length() * 0.5
		var cz := (v[a].z + v[bb].z + v[cc].z) / 3.0
		var band := 0
		while band < nb - 1 and cz >= float(bounds[band + 1]):
			band += 1
		if mounted and band == nb - 1 and int(c0[a * 4 + 1] + 0.5) == 0:
			continue   # (the rider band holds the coat, the sleeves, the cloak: not the horse's neck, the hat, the face, the lance)
		var s: Array = st[band]
		var cr3 := (v[bb] - v[a]).cross(v[cc] - v[a])
		s[5] += absf(cr3.y) * 0.5
		s[6] += absf(cr3.x) * 0.5
		for k in [a, bb, cc]:
			var q := ar / 3.0
			s[0] += q
			s[1] += q * v[k].x
			s[2] += q * v[k].y
			s[3] += q * v[k].x * v[k].x
			s[4] += q * v[k].y * v[k].y
		var cl := int(c0[a * 4 + 1] + 0.5)
		var cr: Color = col[a]
		var lk := cl * 4096 + int(cr.r * 15.0 + 0.5) * 256 + int(cr.g * 15.0 + 0.5) * 16 + int(cr.b * 15.0 + 0.5)
		var hb := band * 2 + (1 if cz >= (float(bounds[band]) + float(bounds[band + 1])) * 0.5 else 0)
		var bl: Dictionary = looks[hb]
		if not bl.has(lk):
			bl[lk] = [0.0, cl, cr, int(c0[a * 4 + 3] + 0.5) & 35]
		(bl[lk] as Array)[0] += ar
		var sk := lk * 128 + int(c0[a * 4] + 0.5)
		var bs: Dictionary = slots[hb]
		bs[sk] = float(bs.get(sk, 0.0)) + ar
	# the head band's reach: the farthest a vertex of its upper half stands from the band's centre (a hat's brim is wider than the head)
	var head_hx := 0.0
	var head_hy := 0.0
	var hs: Array = st[nb - 1]
	if float(hs[0]) > 0.0:
		var hcx: float = hs[1] / hs[0]
		var hcy: float = hs[2] / hs[0]
		var zmid: float = (float(bounds[nb - 1]) + top) * 0.5
		for i in v.size():
			if use[i] == 1 and v[i].z >= zmid:
				head_hx = maxf(head_hx, absf(v[i].x - hcx))
				head_hy = maxf(head_hy, absf(v[i].y - hcy))
	var pv := PackedVector3Array()
	var pn := PackedVector3Array()
	var pc := PackedColorArray()
	var pu := PackedFloat32Array()
	var idx := PackedInt32Array()
	for b in nb:
		var s: Array = st[b]
		if float(s[0]) <= 0.0:
			continue
		# the look of each half of the band (the bottom edge of a card, the top edge): the half's largest surface; the slot the band's most common
		var halves: Array = []
		for h in 2:
			var best := -1
			var best_a := -1.0
			for lk in (looks[b * 2 + h] as Dictionary):
				# (a surface that takes the owner's colour counts TINY_COAT_BIAS times in the bands under the head: a cuirass must not hide the coat)
				var lw := float((looks[b * 2 + h][lk] as Array)[0]) * (TINY_COAT_BIAS if (b < nb - 1 and int((looks[b * 2 + h][lk] as Array)[1]) > 0) else 1.0)
				if lw > best_a:
					best_a = lw
					best = lk
			halves.append(best)
		if halves[0] < 0:
			halves[0] = halves[1]
		if halves[1] < 0:
			halves[1] = halves[0]
		var lo_look: Array = looks[b * 2 if (looks[b * 2] as Dictionary).has(halves[0]) else b * 2 + 1][halves[0]]
		var hi_look: Array = looks[b * 2 + 1 if (looks[b * 2 + 1] as Dictionary).has(halves[1]) else b * 2][halves[1]]
		if int(lo_look[1]) != int(hi_look[1]):
			# (two colour classes cannot blend: the larger surface's look over the whole card)
			if float(lo_look[0]) >= float(hi_look[0]):
				hi_look = lo_look
			else:
				lo_look = hi_look
		var slot := 0
		var slot_a := -1.0
		var sums := {}
		for h in 2:
			for sk in (slots[b * 2 + h] as Dictionary):
				sums[sk] = float(sums.get(sk, 0.0)) + float(slots[b * 2 + h][sk])
		for sk in sums:
			if float(sums[sk]) > slot_a:
				slot_a = float(sums[sk])
				slot = int(sk) % 128
		var cx: float = s[1] / s[0]
		var cy: float = s[2] / s[0]
		# the cards' width: the band's silhouette seen from the front and the side (the surface projected, front and back faces counted once; parts that
		# overlap, an arm before the body, counted once more than they show: TINY_COVER), over the band's height; not under the spread of its vertices
		var span := float(bounds[b + 1]) - float(bounds[b])
		var hx := clampf(maxf(float(s[5]) * 0.25 * TINY_COVER / span, 0.0), 0.05, 0.45)
		var hy := clampf(maxf(float(s[6]) * 0.25 * TINY_COVER / span, 0.0), 0.05, 0.45)
		if b == nb - 1 and mounted:
			# (the rider: the owner-coloured surface's look, its width the torso's, no hat)
			var best_r := -1.0
			var coat: Array = []
			for h in 2:
				for lk in (looks[b * 2 + h] as Dictionary):
					var lr: Array = looks[b * 2 + h][lk]
					if float(lr[0]) > best_r:
						best_r = float(lr[0])
						coat = lr
			lo_look = coat
			hi_look = coat
			hx = clampf(maxf(float(s[5]) * 0.25 * TINY_COVER / rider_span, 0.0), 0.05, 0.45)
			hy = clampf(maxf(float(s[6]) * 0.25 * TINY_COVER / rider_span, 0.0), 0.05, 0.45)
			# (not under the spread of the coat's vertices: as wide as a uniform slab with their variance, the sleeves and the cloak counted)
			hx = clampf(maxf(hx, sqrt(3.0 * maxf(float(s[3]) / float(s[0]) - cx * cx, 0.0))), 0.05, 0.45)
			hy = clampf(maxf(hy, sqrt(3.0 * maxf(float(s[4]) / float(s[0]) - cy * cy, 0.0))), 0.05, 0.45)
		elif b == nb - 1:
			# (the head band: as wide as its brim, and the colour of what covers the head from above, not the face)
			hx = clampf(maxf(hx, head_hx), 0.06, 0.45)
			hy = clampf(maxf(hy, head_hy), 0.06, 0.45)
			lo_look = hi_look
		var z0 := float(bounds[b])
		var z1 := float(bounds[b + 1])
		if b + 1 < nb and float((st[b + 1] as Array)[0]) <= 0.0:
			z1 = float(bounds[b + 2])   # (the next band has no surface: this one stands to its top)
		var lower_empty := true
		for lb in b:
			if float((st[lb] as Array)[0]) > 0.0:
				lower_empty = false
		if lower_empty:
			z0 = float(bounds[0])   # (nothing under this band: it stands from the foot)
		for card in 2:
			var base := pv.size()
			var side := Vector3(0.0, 1.0, 0.0) if card == 0 else Vector3(1.0, 0.0, 0.0)
			var nrm := (side * 0.5 + Vector3(0.0, 0.0, 0.85)).normalized()
			var corners: Array = []
			if card == 0:
				corners = [Vector3(cx - hx, cy, z0), Vector3(cx + hx, cy, z0), Vector3(cx + hx, cy, z1), Vector3(cx - hx, cy, z1)]
			else:
				corners = [Vector3(cx, cy - hy, z0), Vector3(cx, cy + hy, z0), Vector3(cx, cy + hy, z1), Vector3(cx, cy - hy, z1)]
			for p in corners:
				pv.append(p)
				pn.append(nrm)
				var up: bool = p.z > (z0 + z1) * 0.5
				var lk2: Array = hi_look if up else lo_look
				pc.append((lk2[2] as Color).darkened(TINY_DARK))
				pu.append_array([float(slot), float(lk2[1]), 0.0, float(lk2[3])])
			idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var c1 := PackedFloat32Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	for i in pv.size():
		c1.append_array([pv[i].x, pv[i].y, pv[i].z, 0.0])
		uv.append(Vector2(pn[i].x, pn[i].y))
		uv2.append(Vector2(pn[i].z, 0.0))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_INDEX] = idx
	arr[Mesh.ARRAY_VERTEX] = pv
	arr[Mesh.ARRAY_NORMAL] = pn
	arr[Mesh.ARRAY_COLOR] = pc
	arr[Mesh.ARRAY_CUSTOM0] = pu
	arr[Mesh.ARRAY_CUSTOM1] = c1
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	return arr


## The ghost's shader (2026-11-25; docs/design/art_pipeline.md "The figures' ghost"): this file's code again, unshaded and transparent, no depth test,
## drawing only where the figures' pass left the stencil unset (the cards' ghost's test), and writing the stencil itself so the pieces of one man and
## the men on one another do not blend twice.
static func ghost_shader(two_sided := false) -> Shader:
	if two_sided:
		if _ghost_shader_2s == null:
			_ghost_shader_2s = Shader.new()
			_ghost_shader_2s.code = ghost_shader().code.replace("render_mode unshaded, cull_back,", "render_mode unshaded, cull_disabled,")
		return _ghost_shader_2s
	if _ghost_shader == null:
		_ghost_shader = Shader.new()
		# (faces culled as the men's pass does, so the ghost's silhouette is the men's: with both faces drawn the back faces of thin parts showed past it)
		_ghost_shader.code = SHADER.code.replace("render_mode diffuse_lambert, specular_disabled, cull_back, world_vertex_coords;", "render_mode unshaded, cull_back, world_vertex_coords, blend_mix, depth_test_disabled, depth_draw_never;\n#define FIG_GHOST").replace(STENCIL_LINE, "stencil_mode read, write, compare_not_equal, 1;")
	return _ghost_shader


## The outline's width now (m): OL_PX pixels of a 720 px high screen.
func _ol_m() -> float:
	return OL_PX * _cam_size / 720.0


## The nearest tier allowed (0 hero ... tiers - 1 far): `--figures-tier=N` / `?figures_tier=N` (0, 1 or 2) says, else Graphics Low never
## draws the hero figure of a pack with three details (the mid one is the nearest), else 0.
static func max_tier_cap(n_tiers: int) -> int:
	var n := force_tier
	if n < 0:
		for a in SoldierLayer._launch_args():
			var t := str(a)
			if t.begins_with("--figures-tier=") or t.begins_with("--figures_tier="):
				var v := t.get_slice("=", 1)
				if v.is_valid_int():
					n = int(v)
	if n < 0:
		n = 1 if (n_tiers >= 3 and Quality.is_low()) else 0
	return clampi(n, 0, maxi(n_tiers - 1, 0))


## The value of `fig_hide` for these sprite set ids (0..95; others ignored): bit (s % 24) of lane (s / 24).
static func hide_value(ids: Array) -> Vector4i:
	var v := Vector4i.ZERO
	for s in ids:
		var i := int(s)
		if i > 0 and i < HIDE_MAX:
			v[i / 24] |= 1 << (i % 24)
	return v


static func pack_ok() -> bool:
	if _pack == null:
		if not ResourceLoader.exists(PATH):
			return false
		_pack = load(PATH) as ArrayMesh
		if _pack == null or not _pack.has_meta("units"):
			_pack = null
			return false
		_meta = _pack.get_meta("units")
	return not _meta.is_empty()


## The bone texture is read in the vertex stage, as the lift field is: not on a device that failed that (the view's compatible fallback,
## BoardView.vtf_off: the compatible path forced with `--soldiers=cpu` or remembered as the saved preference; `--soldiers=model` itself
## stands for the texture path, SoldierLayer.forced_path) the cards stay there.
static func vtf_ok() -> bool:
	return not BoardView.vtf_off and SoldierLayer.forced_path() != "cpu"


static func unit_keys() -> Array:
	return _meta.keys() if pack_ok() else []


static func info(key: String) -> Dictionary:
	return _meta.get(key, {}) if pack_ok() else {}


## The figures' MultiMeshes for the men of `p_view`'s battle; false (nothing drawn, no card hidden) when the pack is missing, no unit of it is in
## the battle, or the vertex stage cannot read a texture.
func setup(p_view, p_sl) -> bool:
	view = p_view
	sl = p_sl
	if not pack_ok() or sl == null or not vtf_ok():
		return false
	shadow_on = "--figures-shadow=1" in SoldierLayer._launch_args()
	var aabb := AABB(Vector3(-60.0, view.ground_lo - 20.0, -60.0), Vector3(view.field_m.x + 120.0, view.ground_hi - view.ground_lo + 80.0, view.field_m.y + 120.0))
	for key in _meta:
		var base := SpriteAtlas.SETS.find(key) + 1
		if base <= 0:
			continue
		var rr := _collect(key, false)
		if rr.is_empty():
			# (an ENGINE figure, 2026-11-20: the pack's guns; the key's runs come from the engine instances)
			rr = _collect(key, true)
			if rr.is_empty():
				continue
			engine_keys[key] = true
		_build_key(key, rr, aabb)
	if mats.is_empty():
		return false
	_apply_hide()
	# the nearest detail allowed (Graphics Low, --figures-tier=N)
	tier = max_tier_cap(tiers)
	for key in mmis:
		_show_tier(key)
	return true


## The runs [first, count, ...] of the instances of pack key `key`: the men's (engine false) or the engines' (first >= sim.n, their look
## the engine set + 64 x palette: soldier_layer.gd _unit_elook) that draw its set.
func _collect(key: String, engine: bool) -> PackedInt32Array:
	var rr := PackedInt32Array()
	var base := SpriteAtlas.SETS.find(key) + 1
	var n: int = sl.sim.n
	for r in range(0, sl._runs.size(), 3):
		var first: int = sl._runs[r]
		var u: int = sl._runs[r + 2]
		if engine:
			if first >= n and u >= 0 and (sl._unit_elook[u] & 63) == base:
				rr.append(first)
				rr.append(sl._runs[r + 1])
		elif first < n and (sl._unit_look[u] & 63) == base:
			rr.append(first)
			rr.append(sl._runs[r + 1])
	return rr


static func _total(rr: PackedInt32Array) -> int:
	var t := 0
	for q in range(1, rr.size(), 2):
		t += rr[q]
	return t


## One key's material and its MultiMesh per detail (instance counts from the runs).
func _build_key(key: String, rr: PackedInt32Array, aabb: AABB) -> void:
	var e: Dictionary = _meta[key]
	var base := SpriteAtlas.SETS.find(key) + 1
	var mel := SideView.set_id(str(e.get("bay", ""))) if str(e.get("bay", "")) != "" else 0
	var total := _total(rr)
	runs[key] = rr
	counts[key] = total
	sets[key] = [base, mel]
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	BoardView.apply(mat)
	mat.set_shader_parameter("fig_tex", e["tex"])
	var acts := PackedVector4Array()
	var af: PackedFloat32Array = e["acts"]
	for q in range(0, af.size(), 4):
		acts.append(Vector4(af[q], af[q + 1], af[q + 2], af[q + 3]))
	mat.set_shader_parameter("fig_act", acts)
	mat.set_shader_parameter("fig_slots", float(e["slots"]))
	mat.set_shader_parameter("fig_sets", Vector2(float(base), float(mel) if mel > 0 else -1.0))   # (no twin: variant 1 never matches a man)
	mat.set_shader_parameter("fig_kinds", Vector2(float(int(e.get("kind", 0))), float(TWIN_KIND)))
	mat.set_shader_parameter("fig_guard", float(int(e.get("guard", 0))))
	# an engine's figure is every gun alike: no height or build, no hair or skin, no hat, no per-man random (its facing, state and frame are the instance's)
	mat.set_shader_parameter("fig_var", 0.0 if engine_keys.has(key) else 1.0)
	mat.set_shader_parameter("ppm", view.ppm)
	mat.set_shader_parameter("px_per_unit", view.ppm / 1024.0)
	mat.set_shader_parameter("pal_tex", SoldierLayer.palette_texture())
	mat.set_shader_parameter("anim_on", 1.0 if sl.animate else 0.0)
	mats[key] = mat
	if look_mini():
		mat.set_shader_parameter("fig_mini", 1.0)
		var ol := mat.duplicate() as ShaderMaterial
		ol.shader = outline_shader()
		ol.set_shader_parameter("fig_ol", _ol_m())
		ols[key] = ol
		view.mesh_mats.append(ol)
		view.tick_mats.append(ol)
	var pair: Array = []
	var surf: Array = e.get("lods", [e["near"], e["far"]])
	tiers = maxi(tiers, surf.size())
	for lod in surf.size():
		var am := ArrayMesh.new()
		var sf := int(surf[lod])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _pack.surface_get_arrays(sf), [], {}, (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = am
		mm.instance_count = total
		mm.custom_aabb = aabb
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow_on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = "fig3d_%s_%s" % [key, "far" if lod == surf.size() - 1 else ("near" if lod == 0 else "mid")]
		mi.visible = lod == 0   # (the tier is set by the caller)
		add_child(mi)
		pair.append(mi)
	mmis[key] = pair
	if tiny_wanted() != 0:
		_build_tiny(key, mat, surf, total, aabb)
	if ghost_wanted():
		_build_ghost(key, mat, (pair[pair.size() - 1] as MultiMeshInstance3D).multimesh)
	men += total
	view.mesh_mats.append(mat)
	view.tick_mats.append(mat)


## The last tier of a key: the far figure's cards (tiny_arrays), a MultiMesh of the same men, the key's material with the faces not culled.
func _build_tiny(key: String, mat: ShaderMaterial, surf: Array, total: int, aabb: AABB) -> void:
	var arr := tiny_arrays(_pack.surface_get_arrays(int(surf[surf.size() - 1])), tiny_mounted(key))
	if (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		return
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = am
	mm.instance_count = total
	mm.custom_aabb = aabb
	var tm := mat.duplicate() as ShaderMaterial
	tm.shader = tiny_shader()
	tm.set_shader_parameter("fig_blend", 0.0)
	tm.set_shader_parameter("tiny_gain", tiny_gain_of(key))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = tm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (no figure shadow at this size)
	mi.name = "fig3d_%s_tiny" % key
	mi.visible = false
	add_child(mi)
	tinies[key] = mi
	tiny_mats[key] = tm
	view.mesh_mats.append(tm)
	view.tick_mats.append(tm)


## The cards' ghost's gates (View3D: Graphics High, a viewer's side, no `--ghost=0`); the cards' compatible-path gate (the coarse lift grid)
## does not apply: the figures' own pass writes the stencil, on any lift path.
func ghost_wanted() -> bool:
	return not Quality.is_low() and sl.viewer_side >= 0 and not ("--ghost=0" in SoldierLayer._launch_args())


## The ghost of a key: the far figure's MultiMesh drawn again by the ghost shader (the far detail at every zoom: a silhouette needs no more),
## the viewer's living men only. 
func _build_ghost(key: String, mat: ShaderMaterial, mm: MultiMesh) -> void:
	var gm := mat.duplicate() as ShaderMaterial
	gm.shader = ghost_shader()
	gm.set_shader_parameter("own_side", float(sl.viewer_side & 1))
	gm.set_shader_parameter("ghost_k", ghost_k)
	gm.set_shader_parameter("fig_blend", 0.0)
	var gi := MultiMeshInstance3D.new()
	gi.multimesh = mm
	gi.material_override = gm
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi.name = "fig3d_%s_ghost" % key
	add_child(gi)
	ghosts[key] = gi
	ghost_mats[key] = gm
	view.mesh_mats.append(gm)
	view.tick_mats.append(gm)


## The figures' men's pass shown or hidden (the ghost's probe, game/view3d.gd _ghost_probe: the ghost alone where nothing writes stencil).
func set_men_visible(on: bool) -> void:
	for key in mmis:
		if on:
			_show_tier(key)
		else:
			for mi in mmis[key]:
				(mi as MultiMeshInstance3D).visible = false
			if tinies.has(key):
				(tinies[key] as MultiMeshInstance3D).visible = false


## The ghost's strength now (View3D.sync_camera, as the cards').
func set_ghost_k(k: float) -> void:
	ghost_k = k
	for key in ghost_mats:
		(ghost_mats[key] as ShaderMaterial).set_shader_parameter("ghost_k", k)


## The ghost off (the cards' ghost dropped: Graphics Low, the compatible path).
func drop_ghost() -> void:
	for key in ghosts:
		(ghosts[key] as MultiMeshInstance3D).queue_free()
		view.mesh_mats.erase(ghost_mats[key])
		view.tick_mats.erase(ghost_mats[key])
	ghosts.clear()
	ghost_mats.clear()


## The cards of these sets (every model unit's base and twin) are hidden in the men's pass (and the ghost's); engines pass the same
## test (the card shader's `set` is the instance's look, an engine's the engine set).
func _apply_hide() -> void:
	var ids := []
	for key in sets:
		ids.append_array(sets[key])
	var hid := hide_value(ids)
	for m in [view.men_mat, view.ghost_mat]:
		if m != null:
			m.set_shader_parameter("fig_hide", hid)


## Engines were left on the field or taken up (soldier_layer.gd _refresh_engines: the runs changed): the engine keys' runs and
## instance counts again (the men's keys are never touched). Rare: a plain rebuild.
func engines_changed() -> void:
	if sl == null or not pack_ok():
		return
	var aabb := AABB(Vector3(-60.0, view.ground_lo - 20.0, -60.0), Vector3(view.field_m.x + 120.0, view.ground_hi - view.ground_lo + 80.0, view.field_m.y + 120.0))
	var made := false
	for key in _meta:
		if SpriteAtlas.SETS.find(key) < 0:
			continue
		var is_eng := engine_keys.has(key)
		if mats.has(key) and not is_eng:
			continue
		var rr := _collect(key, true)
		if rr.is_empty() and not is_eng:
			continue
		_last.erase(key)
		if not mats.has(key):
			engine_keys[key] = true
			_build_key(key, rr, aabb)
			made = true
			continue
		men -= int(counts.get(key, 0))
		var total := _total(rr)
		if rr.is_empty():
			runs.erase(key)
			sets.erase(key)
			counts.erase(key)
		else:
			runs[key] = rr
			counts[key] = total
			sets[key] = [SpriteAtlas.SETS.find(key) + 1, 0]
		men += total
		for mi in mmis[key]:
			((mi as MultiMeshInstance3D).multimesh as MultiMesh).instance_count = total
		if tinies.has(key):
			((tinies[key] as MultiMeshInstance3D).multimesh as MultiMesh).instance_count = total
	_apply_hide()
	if made:
		for key in mmis:
			_show_tier(key)


## The tier of a unit's own meshes for the global tier: a unit with fewer details than the pack's most keeps its far one last.
func _eff(key: String, t: int) -> int:
	var n: int = (mmis[key] as Array).size() if mmis.has(key) else tiers
	if t >= tiers - 1:
		return n - 1
	return mini(t, maxi(n - 2, 0))


func _show_tier(key: String) -> void:
	var row: Array = mmis[key]
	var q := _eff(key, tier)
	var tn := tiny and tinies.has(key) and q == row.size() - 1
	for i in row.size():
		(row[i] as MultiMeshInstance3D).visible = i == q and not tn
	if tinies.has(key):
		(tinies[key] as MultiMeshInstance3D).visible = tn
	# no frame blend where a man is too small to show it: the far figure, and the mid one on Graphics Low (the blend doubles the bone fetches)
	var blend := 0.0 if (tier >= tiers - 1 or (q >= 1 and (q == row.size() - 1 or Quality.is_low()))) else 1.0
	(mats[key] as ShaderMaterial).set_shader_parameter("fig_blend", blend)
	if ghost_mats.has(key):
		(ghost_mats[key] as ShaderMaterial).set_shader_parameter("fig_blend", blend)   # (the ghost's pose is the men's: the same frames)
	if ols.has(key):
		(ols[key] as ShaderMaterial).set_shader_parameter("fig_blend", blend)
	if ols.has(key):
		(mats[key] as ShaderMaterial).next_pass = ols[key] if q >= 1 or row.size() == 1 else null   # (no line round the hero figure)
	if _last.has(key):
		_drawn_mm(key, row, q).buffer = _last[key]
		_fill_ghost(key, row, q)


## The ghost draws the very MultiMesh the men's pass draws at the tier showing (2026-11-26: its silhouette then lies inside the men's, which write
## the stencil; the far figure's mesh under a nearer tier's poked out past it at the edges: tinted fringes on our own men). No buffer copy.
func _fill_ghost(key: String, row: Array, q: int) -> void:
	if not ghosts.has(key):
		return
	# (the far figure's MultiMesh under another detail: the buffer copied; the last tier's cards are the ghost's too, one buffer)
	var gmm: MultiMesh = _drawn_mm(key, row, row.size() - 1) if not GHOST_SAME_MESH else _drawn_mm(key, row, q)
	(ghosts[key] as MultiMeshInstance3D).multimesh = gmm
	if gmm != _drawn_mm(key, row, q):
		gmm.buffer = _last[key]
	var two := tiny and tinies.has(key) and q == row.size() - 1   # (the last tier's cards are drawn on both faces, so the ghost's)
	var gm := ghost_mats[key] as ShaderMaterial
	var want := ghost_shader(two)
	if gm.shader != want:
		gm.shader = want
	gm.set_shader_parameter("ghost_inset", 0.0 if (two or GHOST_SAME_MESH) else GHOST_INSET)


## The MultiMesh a key draws at detail `q`: the last tier's while it shows (and `q` is the far detail).
func _drawn_mm(key: String, row: Array, q: int) -> MultiMesh:
	if tiny and tinies.has(key) and q == row.size() - 1:
		return (tinies[key] as MultiMeshInstance3D).multimesh
	return (row[q] as MultiMeshInstance3D).multimesh


## The rows of the models' units out of the soldier layer's buffer (12 floats a man), once a tick; each unit's MultiMesh of the tier showing.
func update(buf: PackedFloat32Array) -> void:
	var t0 := Time.get_ticks_usec()
	for key in runs:
		var rr: PackedInt32Array = runs[key]
		var out := PackedFloat32Array()
		if rr.size() == 2:
			out = buf.slice(rr[0] * 12, (rr[0] + rr[1]) * 12)
		else:
			for q in range(0, rr.size(), 2):
				out.append_array(buf.slice(rr[q] * 12, (rr[q] + rr[q + 1]) * 12))
		_last[key] = out
		var row: Array = mmis[key]
		var q := _eff(key, tier)
		_drawn_mm(key, row, q).buffer = out
		_fill_ghost(key, row, q)
	fill_us = Time.get_ticks_usec() - t0


## The tier by the zoom: cam_size is the metres of ground across the screen's height (the camera is orthogonal), vp_h the screen's height in px.
func set_zoom(cam_size: float, vp_h: float) -> void:
	_cam_size = cam_size
	_vp_h = vp_h
	for key in ols:
		(ols[key] as ShaderMaterial).set_shader_parameter("fig_ol", _ol_m())
	var mpx := MAN_SCREEN_M * vp_h / maxf(cam_size, 0.001)
	var th: Array = [HERO_PX, FAR_PX] if tiers == 3 else [FAR_PX]
	var want := tier
	while want < tiers - 1 and mpx < float(th[want]) * (1.0 - HYST):
		want += 1
	var cap := max_tier_cap(tiers)
	want = maxi(want, cap)
	while want > cap and mpx > float(th[want - 1]) * (1.0 + HYST):
		want -= 1
	# the last tier: under TINY_PX while the far figure shows (the same band either side as the tiers)
	var tn := tiny
	var tw := tiny_wanted()
	if want != tiers - 1 or tinies.is_empty():
		tn = false
	elif tw >= 0:
		tn = tw == 1
	elif tn:
		tn = mpx <= TINY_PX * (1.0 + HYST)
	else:
		tn = mpx < TINY_PX * (1.0 - HYST)
	if want != tier or tn != tiny:
		tier = want
		tiny = tn
		for key in mmis:
			_show_tier(key)


## The view's self-check draws the men in a small offscreen viewport (View3D._probe): the figures on that visibility layer meanwhile.
func set_probe(on: bool) -> void:
	for key in mmis:
		for mi in _all_mmis(key):
			if on:
				(mi as MultiMeshInstance3D).layers |= 1 << 19
			else:
				(mi as MultiMeshInstance3D).layers &= ~(1 << 19)


## Every MultiMeshInstance3D of a key: its details and the last tier.
func _all_mmis(key: String) -> Array:
	var out: Array = (mmis[key] as Array).duplicate()
	if tinies.has(key):
		out.append(tinies[key])
	return out


## A man's height on screen now (px).
func man_px() -> float:
	return MAN_SCREEN_M * _vp_h / maxf(_cam_size, 0.001)


func set_shadows(on: bool) -> void:
	shadow_on = on
	for key in mmis:
		for mi in mmis[key]:
			(mi as MultiMeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Triangles one pass draws with the tier showing (the near figure x the men, or the far).
func tris_drawn() -> int:
	var t := 0
	for key in counts:
		if tiny and tinies.has(key):
			t += int(counts[key]) * ((tinies[key] as MultiMeshInstance3D).multimesh.mesh as ArrayMesh).surface_get_array_index_len(0) / 3
		else:
			t += int(counts[key]) * int((_meta[key]["tris"] as Array)[_eff(key, tier)])
	return t


## Vertices one pass draws with the tier showing (each key's mesh of that tier x its men: the welded count; the vertex stage runs once a vertex).
func verts_drawn() -> int:
	var t := 0
	for key in counts:
		var mi := (tinies[key] if (tiny and tinies.has(key)) else (mmis[key] as Array)[_eff(key, tier)]) as MultiMeshInstance3D
		t += int(counts[key]) * (mi.multimesh.mesh as ArrayMesh).surface_get_array_len(0)
	return t


## The cards back (the models' sets shown again) and the models gone.
func drop() -> void:
	for m in [view.men_mat, view.ghost_mat]:
		if m != null:
			m.set_shader_parameter("fig_hide", Vector4i.ZERO)
	for key in mats:
		view.mesh_mats.erase(mats[key])
		view.tick_mats.erase(mats[key])
	for key in tiny_mats:
		view.mesh_mats.erase(tiny_mats[key])
		view.tick_mats.erase(tiny_mats[key])
	drop_ghost()
	for key in ols:
		view.mesh_mats.erase(ols[key])
		view.tick_mats.erase(ols[key])
	queue_free()
