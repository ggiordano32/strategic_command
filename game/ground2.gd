extends RefCounted
## The ground pass (2026-11-16, docs/design/art_pipeline.md "The ground pass"): the switch and the numbers the 3D view's board
## shares with the terrain shader. On only in the 3D view on High (BoardView.v3d, not Quality.is_low()); `--no-ground2` on the
## command line or `?ground2=0` in the web query turns it off. The flat views and Low never see any of it. View only.

const BoardView := preload("res://game/board_view.gd")
const Quality := preload("res://game/quality.gd")

## The tile array's layers (assets/battlekit/ground2/*.png, 512 px each; layer 0 is grass or dry grass by the palette).
const LAYERS := ["", "dirt", "rock", "sand", "plough", "cobble", "flag", "litter"]
const TILE_PX := 512
## Metres a tile repeats over (the shader's constants G2_S8 and G2_S6: 8 m grass, dry, sand, plough, litter; 6 m dirt, cobble, flag, rock).
const REPEAT_M := [8.0, 6.0, 6.0, 8.0, 8.0, 6.0, 6.0, 8.0]
## The soft zone fields' ramp (metres from 0 to 1 across an edge): the shader cuts them at 0.5 +- the wobble / RAMP_M.
const RAMP_M := 2.0
## What the paint's mean is, per tile (measured on the files; the shader divides by these where a palette tints a tile).
const GRASS_MEAN := Vector3(0.334, 0.459, 0.201)
const DRY_MEAN := Vector3(0.582, 0.528, 0.292)
static var force := -1   # tests: 0 off, 1 on (whatever the view and the quality), -1 as the view and the command line say


static func enabled() -> bool:
	if force >= 0:
		return force == 1
	if not BoardView.v3d or Quality.is_low():
		return false
	if "--no-ground2" in OS.get_cmdline_user_args():
		return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "ground2=0":
					return false
	return true


## The array of the eight tiles, mipmaps made here (the imports have none).
static func tile_array(first: String) -> Texture2DArray:
	var imgs: Array[Image] = []
	for i in LAYERS.size():
		var n: String = first if i == 0 else LAYERS[i]
		var img := (load("res://assets/battlekit/ground2/%s.png" % n) as Texture2D).get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGB8)
		img.generate_mipmaps()
		imgs.append(img)
	var t := Texture2DArray.new()
	t.create_from_images(imgs)
	return t
