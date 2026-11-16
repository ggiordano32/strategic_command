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

static var force_off := false   # (a test's switch)
static var _done := false
static var _ok := false
static var src: ArrayMesh
static var tex: Texture2D
static var _info := {}          # piece -> [surface, triangles, [x0, y0, z0, x1, y1, z1], part (0 the source, n its meta "more"[n - 1])]
static var _cache := {}         # piece -> its own one-surface ArrayMesh


## Forgets the decision so the next `ok` looks again (a test's switch flipped, the web's pack mounted later).
static func reset() -> void:
	_done = false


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
