extends RefCounted
## The oblique view's figure sheets (tabletop pass 3, docs/design/art_pipeline.md "Pass 3, the oblique view"): the
## soldier layer's upright figures read their frames from here. View only.
##
## Source, the first that loads:
##  1. assets/sprites_ob (the contract with the art pass): atlas_shade.png, atlas_mask.png, manifest.json with the
##     top-down sheets' unit keys, actions, fps, loop and palettes; per action "frames": {"S": [[x, y, w, h], ...],
##     "SW": ..., "W", "NW", "N", "NE", "E", "SE"} (S faces the camera, which looks north from the south; clockwise),
##     "anchor" at the figure's feet ([ax, ay], or per direction {"S": [ax, ay], ...}), "elevation_deg": 40,
##     "px_per_m": 24 on the ground plane; "mirror": true when only S, SW, W, NW, N are rendered (E, NE, SE are W, NW,
##     SW flipped).
##  2. the stand-in: tools/sprites/iso's iso_heavy_swords sheet (32 degrees, 8 directions, the walk only; d0 faces
##     east, counter-clockwise) for every set but the engines, loaded from the file (it is not imported: desktop runs
##     from the project only). Idle is its first walk frame, attack and the steps its walk; no death (a dead man is
##     drawn flat, the top-down death frame on the ground).
##  3. none: every figure flat (the top-down sprite squashed onto the board).
## A warning is printed once when the real sheets are missing.
##
## The table (`tab`, RGBA float, filter nearest; read in the fragment stage): row = sprite set (SpriteAtlas.SETS index
## + 1), per (action a, direction d, frame f) two texels at column ((a * 8 + d) * max_frames + f) * 2: (x0, y0, w, h) in the
## sheet, (anchor x, anchor y, mirrored, 0). `cells[set]` (a uniform array, read in the vertex stage): the set's
## quad round the feet in sheet px (half width, above, below) and its frame counts per action, 4 bits each
## (idle + 16 walk + 256 attack + 4096 death + 65536 sidestep + 1048576 backstep; 0 = draw that action flat).

const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const SideView := preload("res://game/side_view.gd")
const OB_DIR := "res://assets/sprites_ob/"
const STANDIN_MANIFEST := "res://assets/sprites/manifest.json"
const DIRS: Array[String] = ["S", "SW", "W", "NW", "N", "NE", "E", "SE"]
const ACTIONS: Array[String] = ["idle", "walk", "attack", "death", "sidestep", "backstep", "rest", "crouch", "attack2", "fall", "gallop"]
## The animation set (art_pipeline.md "The animation pilot"): the last five actions of ACTIONS (rest, crouch, attack2, fall, gallop) live
## on pages of their own (assets/sprites_anim: extra texture pages 2 and 3), loaded only when the animation set is on
## (`want_anim`: Graphics High where the texture soldier path is allowed, `--anim-pilot=1` forces it on, `--anim-pilot=0` / `?anim-pilot=0` off). Their
## frame counts ride in `cells2` (4 bits each: rest, crouch, attack2, fall, gallop, then the set's kind), zero while the set is off,
## so the view draws today's frames: rest -> idle, the crouch's squash, attack2 -> attack, fall -> death, gallop -> walk.
const PILOT_FIRST := 6
const ANIM_DIR := "res://assets/sprites_anim/"
static var forced := _forced_flag()          # -1 unset, 0 off, 1 on
static var anim := false                     # the animation set is loaded and in use
static var cells2 := PackedVector4Array()    # per set (set >> 2, set & 3): rest + 16 crouch + 256 attack2 + 4096 fall + 65536 gallop + 1048576 kind
static var shade2: Texture2D                 # the extra pages (the shader's ANIM_PAGES variant): stacked after the base pages
static var mask2: Texture2D
static var shade3: Texture2D
static var mask3: Texture2D
static var sheet2 := Vector2(1.0, 1.0)
static var sheet3 := Vector2(1.0, 1.0)
static var split2 := 1048576.0
static var split3 := 1048576.0
static var anim_pages := 0
static var anim_bytes := 0                   # texture bytes the extras hold (RGBA8, no mipmaps)
static var _base_entries := {}
static var _anim_entries := {}
const ENGINES: Array[String] = ["bolt_thrower", "stone_thrower", "scorpion", "cannon", "mortar", "naval_gun"]
const SETS := 64

static var _done := false
static var source := ""            # "sprites_ob", "standin" or "" (flat)
static var shade: Texture2D
static var mask: Texture2D
## The sheets are two pages (no side over 4096, game/sprite_pages_ob.gdshaderinc): shade / mask are page 0, these page 1
## (the same textures when there is one page), `split` the stacked row where page 1 starts, `sheet1` its size.
static var shade1: Texture2D
static var mask1: Texture2D
static var split := 1048576.0
static var sheet1 := Vector2(1.0, 1.0)
const MANIFEST_VERSION := 2
static var tab: ImageTexture
static var cells := PackedVector4Array()
static var max_frames := 8
static var ppm := 24.0
static var elevation := 40.0
static var sheet := Vector2(1.0, 1.0)      # page 0's size
static var load_error := ""
static var _kind := {}                     # set -> 1 a musket pose (attack2 = loading), 2 a bow (nocking), absent: any other


## --anim-pilot=0 / 1 (the web: ?anim-pilot=0 / 1): the animation set off / forced on; unset: -1 (Quality and path decide).
static func _forced_flag() -> int:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--anim-pilot=0":
			return 0
		if str(a) == "--anim-pilot=1":
			return 1
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q != null:
			if "anim-pilot=0" in str(q):
				return 0
			if "anim-pilot=1" in str(q):
				return 1
	return -1


## --duel=0 (the web: ?duel=0): the fighting men play today's looped attack, facing the sim's way; unset: on where the set is on.
static var duel := _duel_flag()


static func _duel_flag() -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--duel=0":
			return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q != null and "duel=0" in str(q):
			return false
	return true


## --side=0 (the web: ?side=0): no melee sets (game/side_view.gd): every man keeps his normal set; unset: on.
static var side := _side_flag()


static func _side_flag() -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--side=0":
			return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q != null and "side=0" in str(q):
			return false
	return true


## Whether a battle on this path and Graphics setting wants the animation set: on by default at High where the texture soldier path is allowed, off
## at Low and on the compatible path (the Tab S7), the flag decides either way.
static func want_anim(gpu_path: bool, low: bool) -> bool:
	if forced >= 0:
		return forced == 1
	return gpu_path and not low


## Loads the animation pages (assets/sprites_anim: the pack's second download on the web) and rebuilds the tables with them;
## false (nothing changes) when they are missing or need more than two pages.
static func enable_anim() -> bool:
	if anim:
		return true
	if source != "sprites_ob" or _base_entries.is_empty():
		return false
	var man := _json(ANIM_DIR + "manifest.json")
	if man.is_empty() or int(man.get("version", 0)) != 1:
		return false
	var pages: Array = (man.get("atlas", {}) as Dictionary).get("pages", [])
	if pages.is_empty() or pages.size() > 2:
		return false
	var ts: Array = []
	for pg in pages:
		ts.append(_tex(ANIM_DIR + str(pg["shade"])))
		ts.append(_tex(ANIM_DIR + str(pg["mask"])))
	for t in ts:
		if t == null:
			return false
	var base_h: float = split + sheet1.y if split < 1000000.0 else sheet.y
	shade2 = ts[0]
	mask2 = ts[1]
	sheet2 = Vector2(shade2.get_width(), shade2.get_height())
	split2 = base_h
	shade3 = shade2
	mask3 = mask2
	sheet3 = sheet2
	split3 = 1048576.0
	if pages.size() > 1:
		shade3 = ts[2]
		mask3 = ts[3]
		sheet3 = Vector2(shade3.get_width(), shade3.get_height())
		split3 = base_h + sheet2.y
	anim_pages = pages.size()
	anim_bytes = 0
	for t in ts:
		anim_bytes += (t as Texture2D).get_width() * (t as Texture2D).get_height() * 4
	_kind = {}
	var extra := _collect(man.get("units", {}), base_h, bool(man.get("mirror", false)))
	_anim_entries = extra
	var merged := {}
	for k in _base_entries:
		merged[k] = (_base_entries[k] as Dictionary).duplicate()
	for k in extra:
		if not merged.has(k):
			merged[k] = {}
		for a in extra[k]:
			merged[k][a] = extra[k][a]
	anim = true
	_build(merged)
	return true


## The base tables only (the extra pages freed): the view falls back to today's frames at once.
static func disable_anim() -> void:
	if not anim:
		return
	anim = false
	shade2 = null
	mask2 = null
	shade3 = null
	mask3 = null
	anim_pages = 0
	anim_bytes = 0
	_anim_entries = {}
	_build(_base_entries)


## Forgets a failed decision so the next `ensure` looks again (game/oblique_pack.gd mounted the pack).
static func reset() -> void:
	if source != "sprites_ob":
		_done = false
		source = ""


## Loads the sheets once per session; true when upright figures are available.
static func ensure() -> bool:
	if _done:
		return source != ""
	_done = true
	cells.resize(SETS)
	cells.fill(Vector4.ZERO)
	if _load_ob():
		source = "sprites_ob"
	elif _load_standin():
		source = "standin"
		print("oblique view: no assets/sprites_ob: the stand-in figures (tools/sprites/iso)")
	else:
		print("oblique view: no assets/sprites_ob (the web export leaves it out): the figures are drawn flat")
	return source != ""


static func _tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	var gp := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(path) and not FileAccess.file_exists(gp):
		return null
	var img := Image.load_from_file(gp)
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


## entries[set][action][dir] = {"frames": [[x, y, w, h], ...], "anchor": Vector2, "flip": bool}
static func _build(entries: Dictionary) -> void:
	max_frames = 1
	for s in entries:
		for a in entries[s]:
			for d in entries[s][a]:
				max_frames = maxi(max_frames, (entries[s][a][d]["frames"] as Array).size())
	max_frames = mini(max_frames, 15)
	var w := ACTIONS.size() * 8 * max_frames * 2
	var img := Image.create(w, SETS, false, Image.FORMAT_RGBAF)
	cells2 = PackedVector4Array()
	cells2.resize(SETS >> 2)
	for s in entries:
		var hw := 0.0
		var top := 0.0
		var bot := 0.0
		var packed := 0
		var packed2 := 0
		for a in entries[s]:
			var nmin := 99
			for d in entries[s][a]:
				var e: Dictionary = entries[s][a][d]
				var fr: Array = e["frames"]
				var an: Vector2 = e["anchor"]
				nmin = mini(nmin, mini(fr.size(), max_frames))
				for f in mini(fr.size(), max_frames):
					var r: Array = fr[f]
					var col := ((int(a) * 8 + int(d)) * max_frames + f) * 2
					img.set_pixel(col, int(s), Color(float(r[0]), float(r[1]), float(r[2]), float(r[3])))
					img.set_pixel(col + 1, int(s), Color(an.x, an.y, 1.0 if bool(e["flip"]) else 0.0, 0.0))
					hw = maxf(hw, maxf(an.x, float(r[2]) - an.x))
					top = maxf(top, an.y)
					bot = maxf(bot, float(r[3]) - an.y)
			if (entries[s][a] as Dictionary).size() == 8 and nmin > 0 and nmin < 99:
				if int(a) < PILOT_FIRST:
					packed += nmin * [1, 16, 256, 4096, 65536, 1048576][int(a)]
				elif anim:
					packed2 += mini(nmin, 15) << (4 * (int(a) - PILOT_FIRST))
		if anim and packed2 > 0:
			packed2 += int(_kind.get(int(s), 0)) << 20
		cells[int(s)] = Vector4(ceilf(hw) + 1.0, ceilf(top) + 1.0, ceilf(bot) + 1.0, float(packed))
		var c2 := cells2[int(s) >> 2]
		c2[int(s) & 3] = float(packed2)
		cells2[int(s) >> 2] = c2
	tab = ImageTexture.create_from_image(img)


## The sheet uniforms of a soldier material (both pages, the split and the sizes).
static func apply_sheets(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("ob_shade", shade)
	mat.set_shader_parameter("ob_mask", mask)
	mat.set_shader_parameter("ob_shade1", shade1)
	mat.set_shader_parameter("ob_mask1", mask1)
	mat.set_shader_parameter("ob_sheet", sheet)
	mat.set_shader_parameter("ob_sheet1", sheet1)
	mat.set_shader_parameter("ob_split", split)
	if anim:
		mat.set_shader_parameter("ob_shade2", shade2)
		mat.set_shader_parameter("ob_mask2", mask2)
		mat.set_shader_parameter("ob_shade3", shade3)
		mat.set_shader_parameter("ob_mask3", mask3)
		mat.set_shader_parameter("ob_sheet2", sheet2)
		mat.set_shader_parameter("ob_sheet3", sheet3)
		mat.set_shader_parameter("ob_split2", split2)
		mat.set_shader_parameter("ob_split3", split3)


## The sheets' folder: assets/sprites_ob, or --sprites-ob-dir=PATH (a testing aid: a folder of the same layout).
static func _dir() -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--sprites-ob-dir="):
			return str(a).get_slice("=", 1).trim_suffix("/") + "/"
	return OB_DIR


static func _load_ob(dir_in := "") -> bool:
	var dir := dir_in if dir_in != "" else _dir()
	var man := _json(dir + "manifest.json")
	if man.is_empty():
		return false
	if int(man.get("version", 0)) != MANIFEST_VERSION:
		load_error = "%smanifest.json is version %s, this build reads version %d (re-pack: python3 tools/sprites/pack.py --oblique --repack)" % [dir, str(man.get("version", "none")), MANIFEST_VERSION]
		push_warning("oblique view: " + load_error)
		return false
	var at: Dictionary = man.get("atlas", {})
	var pages: Array = at.get("pages", [])
	if pages.is_empty() or pages.size() > 2:
		load_error = dir + "manifest.json has no atlas.pages (one or two)"
		push_warning("oblique view: " + load_error)
		return false
	shade = _tex(dir + str((pages[0] as Dictionary)["shade"]))
	mask = _tex(dir + str((pages[0] as Dictionary)["mask"]))
	if shade == null or mask == null:
		return false
	sheet = Vector2(shade.get_width(), shade.get_height())
	shade1 = shade
	mask1 = mask
	split = 1048576.0
	sheet1 = sheet
	if pages.size() > 1:
		shade1 = _tex(dir + str((pages[1] as Dictionary)["shade"]))
		mask1 = _tex(dir + str((pages[1] as Dictionary)["mask"]))
		if shade1 == null or mask1 == null:
			return false
		split = float(at["split"])
		sheet1 = Vector2(shade1.get_width(), shade1.get_height())
	ppm = float(man.get("px_per_m", 24.0))
	elevation = float(man.get("elevation_deg", 40.0))
	if absf(elevation - 40.0) > 0.5:
		push_warning("oblique view: assets/sprites_ob is rendered at %.1f degrees, the board at 40" % elevation)
	var mirror := bool(man.get("mirror", false))
	var units: Dictionary = man.get("units", {})
	_kind = {}
	var entries := _collect(units, 0.0, mirror)
	if entries.is_empty():
		return false
	_base_entries = entries
	_build(entries)
	return true


## entries[set][action][dir] from a manifest's units (the base sheets, or the animation pages with their rows shifted by y_off).
static func _collect(units: Dictionary, y_off: float, mirror: bool) -> Dictionary:
	var entries := {}
	var keys: Array = SideView.all_sets()   # (the top-down pack's sets, then the melee sets: oblique pack only)
	for si in keys.size():
		var key: String = keys[si]
		if not units.has(key):
			continue
		var acts: Dictionary = (units[key] as Dictionary).get("actions", {})
		var pose := str((units[key] as Dictionary).get("pose", ""))
		if pose == "musket" or pose == "archer":
			_kind[si + 1] = 1 if pose == "musket" else 2
		if si >= SpriteAtlas.SETS.size():
			_kind[si + 1] = 3   # a melee set: its men's unit may carry a gun, the set has no flash and no loading (soldiers3d.gdshaderinc)
		var per_a := {}
		for a in ACTIONS.size():
			if y_off > 0.0 and a < PILOT_FIRST:
				continue
			var ad: Dictionary = acts.get(ACTIONS[a], {})
			var frames = ad.get("frames", {})
			if not (frames is Dictionary):
				continue
			var per_d := {}
			for d in 8:
				var dn: String = DIRS[d]
				var src := dn
				# A mirrored sheet lists SE, E, NE with the SW, W, NW frames, to be drawn flipped about the anchor.
				var flip := mirror and dn in ["SE", "E", "NE"]
				if not (frames as Dictionary).has(dn):
					# Mirrored sheets ("mirror": true): E, NE, SE are W, NW, SW flipped.
					var m := {"E": "W", "NE": "NW", "SE": "SW"}
					if m.has(dn) and (frames as Dictionary).has(m[dn]):
						src = m[dn]
						flip = true
					else:
						continue
				var anc = ad.get("anchor", [0.0, 0.0])
				if anc is Dictionary:
					anc = (anc as Dictionary).get(src, [0.0, 0.0])
				var fr_list: Array = frames[src]
				if y_off > 0.0:
					var shifted: Array = []
					for r in fr_list:
						shifted.append([r[0], float(r[1]) + y_off, r[2], r[3]])
					fr_list = shifted
				per_d[d] = {"frames": fr_list, "anchor": Vector2(float(anc[0]), float(anc[1])), "flip": flip}
			if not per_d.is_empty():
				per_a[a] = per_d
		if not per_a.is_empty():
			entries[si + 1] = per_a
	return entries


static func _load_standin() -> bool:
	var man := _json(STANDIN_MANIFEST)
	var iso: Dictionary = man.get("iso", {})
	if iso.is_empty():
		return false
	shade = _tex(str(iso["shade"]))
	mask = _tex(str(iso["mask"]))
	if shade == null or mask == null:
		return false
	sheet = Vector2(shade.get_width(), shade.get_height())
	shade1 = shade
	mask1 = mask
	split = 1048576.0
	sheet1 = sheet
	ppm = float(man.get("px_per_m", 24.0))
	elevation = float(iso.get("elevation_deg", 32.0))
	var dirs: Dictionary = iso["directions"]
	# Contract direction d (0 S, clockwise) <- the iso sheet's (d0 east, counter-clockwise): (6 - d) mod 8.
	var walk := {}
	var idle := {}
	for d in 8:
		var e: Dictionary = dirs["d%d" % posmod(6 - d, 8)]
		var an: Array = e["anchor"]
		walk[d] = {"frames": e["frames"], "anchor": Vector2(float(an[0]), float(an[1])), "flip": false}
		idle[d] = {"frames": [e["frames"][0]], "anchor": Vector2(float(an[0]), float(an[1])), "flip": false}
	var entries := {}
	for si in SpriteAtlas.SETS.size():
		if SpriteAtlas.SETS[si] in ENGINES:
			continue
		entries[si + 1] = {0: idle, 1: walk, 2: walk, 4: walk, 5: walk}
	_build(entries)
	return true
