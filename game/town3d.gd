extends RefCounted
## The towns' models for the 3D battle view (2026-11-15, the Spanish pilot; docs/design/art_pipeline.md "Town models"; the owner:
## "you need to take a crack at the walls, buildings, and accessories in the cities, towns, and forts, while keeping the time period
## and themes in mind"). assets/battlekit_ob/town3d.res (one ArrayMesh, a surface per piece; tools/battlekit/export_town.py +
## town3d_res.gd) and town3d_albedo.png (the painted swatch atlas). The pieces carry the kit's names and frame (game/kit3d.gd: x the
## piece's right, y up, the street front at -z, the footprint's middle at the origin) and its mask classes, and draw with
## game/town3d.gdshader (the kit's mesh shader with a baked vertex occlusion). Missing, or `--no-town3d` / `?town3d=0` (a testing
## aid: the old kit's meshes), `ok()` is false. View only.

const PATH := "res://assets/battlekit_ob/town3d.res"
const TEX_PATH := "res://assets/battlekit_ob/town3d_albedo.png"
const SHADER := preload("res://game/town3d.gdshader")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const Quality := preload("res://game/quality.gd")

## The nation that built a town sets the model set it draws (2026-11-16): the key prefix by the starting owner's faction key
## (the campaign pack's data); any other faction, and a battle that names no region, draw the Spanish set (no prefix).
const NATION_PREFIX := {"england": "en_", "france": "fr_", "dutch": "nl_", "brethren": "pi_"}
## The West's native towns (the oppidum kit) by the starting owner too: the Itza and the Miskito (2026-11-16).
const NATIVE_PREFIX := {"itza": "it_", "miskito": "mi_"}
## The Rome pack's towns by the builder culture of the building (the kit's i_cul: LATIN 0, GREEK 1, PUNIC 2, CELTIC 3).
const CULTURE_PREFIX := ["ro_", "gr_", "pu_", "ce_"]
## The wall pieces: square towers (Roman, Punic), round drums (Greek, Gallic), the gate fronts and the palisade's.
const WALL_KEYS := ["tw_sq_ro", "tw_sq_pu", "tw_rd_gr", "tw_rd_ce", "gt_ro", "gt_gr", "gt_pu", "gt_ce", "gt_pal"]
## Landmark and civic pieces whose plain key is drawn in any town of the culture rule (they have no Spanish twin).
const LANDMARKS := ["lm_acropolis", "lm_byrsa", "lm_cothon", "lm_euryalus", "lm_greek_temple", "cv_itza_temple", "cv_maya_pyramid"]

static var force_off := false   # (a test's switch)
static var force_culture_off := false   # (a test's switch: Rome-pack and native towns draw the old meshes)
static var force_rocks_off := false   # (a test's switch: the outcrops draw the old kit's rock pieces)
static var force_walls_off := false   # (a test's switch: the rings draw the old towers and bare gates)
static var force_nation_off := false   # (a test's switch: every town draws the Spanish set)
static var _pfx_cache := {}     # "pack:seed" -> prefix
static var _done := false
static var _ok := false
static var src: ArrayMesh
static var tex: Texture2D
static var _info := {}          # piece -> [surface, triangles, [x0, y0, z0, x1, y1, z1], part (0 the source, n its meta "more"[n - 1])]
static var _cache := {}         # piece -> its own one-surface ArrayMesh


## Forgets the decision so the next `ok` looks again (a test's switch flipped, the web's pack mounted later).
static func reset() -> void:
	_done = false
	_pfx_cache.clear()


static func ok() -> bool:
	if not _done:
		_done = true
		_ok = _load()
	return _ok


static func _off() -> bool:
	if force_off or "--no-town3d" in OS.get_cmdline_user_args():
		return true
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "town3d=0":
					return true
	return false


## `--no-nation3d` / `?nation3d=0` (a testing aid: every town draws the Spanish set).
static func nation_off() -> bool:
	if force_nation_off or "--no-nation3d" in OS.get_cmdline_user_args():
		return true
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "nation3d=0":
					return true
	return false


## The outcrops (the kit's rock_a, rock_b, rock_c) draw as the pack's rk_a, rk_b, rk_c boulders (2026-11-16): the town models' gate,
## and not Graphics Low; `--no-rocks3d` / `?rocks3d=0` (a testing aid: the old pieces).
static func rocks_on() -> bool:
	if force_rocks_off or Quality.is_low() or not ok() or "--no-rocks3d" in OS.get_cmdline_user_args():
		return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "rocks3d=0":
					return false
	return has("rk_a") and has("rk_b") and has("rk_c")


## The wall towers and gate fronts (game/walls3d.gd, 2026-11-16): the town models' gate, and not Graphics Low; `--no-walls3d` /
## `?walls3d=0` (a testing aid: the old rows and meshes).
static func walls_on() -> bool:
	if force_walls_off or Quality.is_low() or not ok() or "--no-walls3d" in OS.get_cmdline_user_args():
		return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "walls3d=0":
					return false
	for k in WALL_KEYS:
		if not has(k):
			return false
	return true


## `--no-culture3d` / `?culture3d=0` (a testing aid: the Rome pack's and the native towns draw the old kit's meshes).
static func culture_off() -> bool:
	if force_culture_off or "--no-culture3d" in OS.get_cmdline_user_args():
		return true
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "culture3d=0":
					return true
	return false


## The key prefix of the culture rule's set for a building of culture `cul` in a town with layout `lay` (not a West European town):
## the Rome pack by the building's culture, a West native town by its starting owner (nation_prefix), else "" (the old meshes).
static func cult_prefix(lay: Dictionary, cul: int) -> String:
	if culture_off() or not ok() or lay.is_empty() or int(lay.get("west", 0)) != 0:
		return ""
	if CData.pack == "rome":
		var c := cul & 7
		return str(CULTURE_PREFIX[c]) if c < CULTURE_PREFIX.size() else ""
	return nation_prefix(lay, true)


## The model key of piece `name` under the culture rule: the prefixed key when the pack has it, a landmark's plain key, else ""
## (draw the old mesh: never the Spanish piece).
static func key_for_culture(prefix: String, name: String) -> String:
	if prefix != "" and has(prefix + name):
		return prefix + name
	if name in LANDMARKS and has(name):
		return name
	return ""


## The key prefix of the set a town draws: "en_", "fr_", "nl_", "pi_" or "" (the Spanish set). The battle carries no region, but its
## city record carries the settlement's battle-map seed, which a campaign fixes for good (CState.default_city_seed(r)): the region is
## the one of the loaded pack with that seed, and the set follows the faction whose start list holds it (the town's builder, not
## its holder today). No match (a custom scenario, a lesson, the Rome pack) is "". Reads rules data, writes none.
static func nation_prefix(city: Dictionary, natives := false) -> String:
	if (nation_off() and not natives) or not ok() or not city.has("seed"):
		return ""
	var sd := int(city["seed"])
	var ck := "%s:%d:%d" % [CData.pack, sd, 1 if natives else 0]
	if _pfx_cache.has(ck):
		return str(_pfx_cache[ck])
	var out := ""
	var found := ""
	var n := 0
	for r in CData.REGIONS.size():
		if CState.default_city_seed(r) == sd:
			found = str(CData.REGIONS[r]["key"])
			n += 1
	if n == 1:
		for f in CData.FACTIONS.size():
			if found in (CData.FACTIONS[f]["regions"] as Array):
				out = str((NATIVE_PREFIX if natives else NATION_PREFIX).get(str(CData.FACTIONS[f]["key"]), ""))
				break
	_pfx_cache[ck] = out
	return out


## The model key to draw for piece `name` in the set `prefix`: the prefixed key when the pack has it, else the plain one.
static func key_for(prefix: String, name: String) -> String:
	if prefix != "" and has(prefix + name):
		return prefix + name
	return name


static func _load() -> bool:
	if _off():
		return false
	if not ResourceLoader.exists(PATH) or not ResourceLoader.exists(TEX_PATH):
		return false
	src = load(PATH) as ArrayMesh
	tex = load(TEX_PATH) as Texture2D
	if src == null or tex == null or not src.has_meta("models"):
		return false
	_info = src.get_meta("models")
	_cache.clear()
	_lod_cache.clear()
	_lod_tris.clear()
	return not _info.is_empty()


static func has(piece: String) -> bool:
	return ok() and _info.has(piece)


## The piece's mesh (a surface of the source, cut out once), or null.
static func mesh(piece: String) -> ArrayMesh:
	if not has(piece):
		return null
	if _cache.has(piece):
		return _cache[piece]
	var am := ArrayMesh.new()
	var e: Array = _info[piece]
	var part := int(e[3]) if e.size() > 3 else 0
	var from: ArrayMesh = src
	if part > 0:
		# (an ArrayMesh holds 256 surfaces at most: the pack's later pieces are in further meshes)
		var more: Array = src.get_meta("more", [])
		if part > more.size():
			return null
		from = more[part - 1]
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, from.surface_get_arrays(int(e[0])))
	am.surface_set_name(0, piece)
	_cache[piece] = am
	return am


## The building's lighter forms (2026-11-25, docs/design/art_pipeline.md "The scene's load"): the same vertices, fewer triangles. The
## wall, roof and ground swatches (SURFACE) are the house's body and stay; the small dressing on them (window frames, sills, trims,
## rails, beams' ends, pots, goods: the other swatches) goes when its triangle is small. LITE (level 1) leaves out the dressing under
## LITE_M2 (a third to a half of a house's triangles, about 1 % of its surface): the near tier's shadow caster. FAR (level 2) leaves
## out the dressing under FAR_M2 and the body's slivers under SLIVER_M2 (about 57 % fewer): what the far tier draws, where a man is a
## few pixels tall. BODY (level 3) is the walls and roofs alone (no dressing at all): the far tier's shadow caster. Plants, pieces with fewer than LOD_MIN triangles and pieces made of small parts (LOD_KEEP) keep their one form.
## (the swatch index, row x 8 + column of the atlas, tools/battlekit/export_town.py REGS: plaster to cobble, wood, wood_grey, thatch,
## earth, floor, coral, render, arch, rock, turf, shingle, slate, halftimber)
const SURFACE := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 21, 25, 35, 36, 37, 38, 52, 53, 54, 55, 56]
const LITE_M2 := 0.05
const FAR_M2 := 0.3
const SLIVER_M2 := 0.02
const LOD_MIN := 200
const LOD_KEEP := [1.0, 0.95, 0.85, 0.3]   # a lighter form keeps at least this share of the piece's surface, or the next form up stands
static var _lod_cache := {}     # "piece:level" -> ArrayMesh
static var _lod_tris := {}      # "piece:level" -> its triangles


## The piece's form at level 0 (its mesh), 1 (LITE), 2 (FAR) or 3 (BODY); a plant or a small piece is its mesh at every level.
static func mesh_lod(piece: String, level: int) -> ArrayMesh:
	var full := mesh(piece)
	if level <= 0 or full == null or piece.begins_with("pl_") or tris(piece) < LOD_MIN:
		return full
	var ck := "%s:%d" % [piece, level]
	if _lod_cache.has(ck):
		return _lod_cache[ck]
	var arr := full.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	var dress_m2: float = [0.0, LITE_M2, FAR_M2, INF][level]
	var body_m2 := 0.0 if level == 1 else SLIVER_M2
	var all_m2 := 0.0
	var kept_m2 := 0.0
	for t in ix.size() / 3:
		var a := ix[t * 3]
		var p0 := v[a]
		var ar := (v[ix[t * 3 + 1]] - p0).cross(v[ix[t * 3 + 2]] - p0).length() * 0.5
		var c := uv[a]
		var sw := clampi(int(c.y * 8.0), 0, 7) * 8 + clampi(int(c.x * 8.0), 0, 7)
		all_m2 += ar
		if ar >= (body_m2 if sw in SURFACE else dress_m2):
			kept_m2 += ar
			keep.append(a)
			keep.append(ix[t * 3 + 1])
			keep.append(ix[t * 3 + 2])
	if kept_m2 < float(LOD_KEEP[level]) * all_m2 or keep.is_empty():
		# (a piece made of its small parts, a stake palisade, a cart, a pier: the lighter form would lose it; the next form up stands)
		var up := mesh_lod(piece, level - 1)
		_lod_cache[ck] = up
		_lod_tris[ck] = lod_tris(piece, level - 1)
		return up
	arr[Mesh.ARRAY_INDEX] = keep
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_name(0, piece)
	_lod_cache[ck] = am
	_lod_tris[ck] = keep.size() / 3
	return am


## The triangles of the piece's form at `level` (mesh_lod).
static func lod_tris(piece: String, level: int) -> int:
	var ck := "%s:%d" % [piece, level]
	if level > 0 and not _lod_tris.has(ck):
		mesh_lod(piece, level)
	return int(_lod_tris.get(ck, tris(piece)))


## The piece's bounds in its own frame (m): the foot goes 1.2 m under y 0.
static func box(piece: String) -> AABB:
	if not has(piece):
		return AABB()
	var b: Array = (_info[piece] as Array)[2]
	return AABB(Vector3(float(b[0]), float(b[1]), float(b[2])), Vector3(float(b[3]) - float(b[0]), float(b[4]) - float(b[1]), float(b[5]) - float(b[2])))


## The piece and its variants in the resource (`name`, `name.b`, `name.c`, ...): pick one by a stable hash of the lot.
static func variants(piece: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not has(piece):
		return out
	out.append(piece)
	for sfx in [".b", ".c", ".d", ".e"]:
		if _info.has(piece + sfx):
			out.append(piece + sfx)
	return out


static func tris(piece: String) -> int:
	return int((_info[piece] as Array)[1]) if has(piece) else 0


static func pieces() -> Array:
	return _info.keys() if ok() else []
