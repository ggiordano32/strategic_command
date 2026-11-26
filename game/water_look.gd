extends RefCounted
## The water of its place (2026-11-26, owner: "make the water in the battle look a little more real, similar to where they are
## actually fighting"). One small table of palettes and one chooser, shared by the sea battle (game/sea_look.gd: the water shader's
## six depth stops and the clarity / foam / roughness / sky uniforms) and the land battle's ground shader (game/terrain_layer.gd: rivers,
## the sea at a coast, the lake of Tayasal). View only; nothing here touches the sim.
##
## A palette: `bed` the bottom's own colour (sand, silt, weed), `clear` the light tone over it a few metres down (red light is absorbed
## first, so this is where the water's own colour starts), `mid` and `deep`; `clar` how fast depth takes the bottom away (1 = the
## Caribbean's reef water, 0.3 = a brown river); `foam` the lace amount, `rough` the surface's wave size (1 = the sea's old swell
## look), `refl` how much sky the surface throws back at a grazing eye. The chooser reads only what the battle knows: the pack, the
## ground palette, the water kind (sea, river, lake) and, for a sea battle from the campaign, the region (its key and area).

const SEA := 0
const RIVER := 1
const LAKE := 2

## The table. Colours as the water shader grades them (the sea shader's old stops were of this kind).
const PAL := {
	# West (Caribbean, 1650)
	"w_island": {"bed": Vector3(0.84, 0.83, 0.66), "clear": Vector3(0.15, 0.55, 0.60), "mid": Vector3(0.05, 0.37, 0.62),
		"deep": Vector3(0.04, 0.27, 0.57), "clar": 1.35, "foam": 1.0, "rough": 1.0, "refl": 1.0},
	"w_main": {"bed": Vector3(0.70, 0.72, 0.54), "clear": Vector3(0.13, 0.45, 0.45), "mid": Vector3(0.05, 0.31, 0.44),
		"deep": Vector3(0.05, 0.27, 0.44), "clar": 0.8, "foam": 0.9, "rough": 0.95, "refl": 0.9},
	"w_silty": {"bed": Vector3(0.50, 0.50, 0.32), "clear": Vector3(0.34, 0.55, 0.38), "mid": Vector3(0.20, 0.40, 0.30),
		"deep": Vector3(0.10, 0.25, 0.22), "clar": 0.4, "foam": 0.6, "rough": 0.7, "refl": 0.8},
	"w_river": {"bed": Vector3(0.40, 0.33, 0.19), "clear": Vector3(0.40, 0.40, 0.24), "mid": Vector3(0.19, 0.29, 0.20),
		"deep": Vector3(0.09, 0.17, 0.13), "clar": 0.3, "foam": 0.45, "rough": 0.45, "refl": 0.9},
	"w_lake": {"bed": Vector3(0.56, 0.62, 0.44), "clear": Vector3(0.28, 0.64, 0.50), "mid": Vector3(0.11, 0.45, 0.40),
		"deep": Vector3(0.05, 0.28, 0.30), "clar": 0.7, "foam": 0.3, "rough": 0.3, "refl": 1.1},
	# Rome (the Mediterranean, 280 BC)
	"r_med": {"bed": Vector3(0.74, 0.74, 0.64), "clear": Vector3(0.13, 0.46, 0.58), "mid": Vector3(0.04, 0.26, 0.54),
		"deep": Vector3(0.02, 0.10, 0.36), "clar": 0.85, "foam": 0.9, "rough": 0.9, "refl": 1.0},
	"r_rocky": {"bed": Vector3(0.58, 0.62, 0.55), "clear": Vector3(0.09, 0.38, 0.47), "mid": Vector3(0.03, 0.24, 0.43),
		"deep": Vector3(0.02, 0.12, 0.30), "clar": 0.8, "foam": 1.1, "rough": 1.0, "refl": 1.0},
	"r_north": {"bed": Vector3(0.60, 0.60, 0.50), "clear": Vector3(0.30, 0.52, 0.50), "mid": Vector3(0.17, 0.36, 0.42),
		"deep": Vector3(0.09, 0.21, 0.30), "clar": 0.6, "foam": 1.4, "rough": 1.4, "refl": 0.9},
	"r_river": {"bed": Vector3(0.48, 0.44, 0.28), "clear": Vector3(0.38, 0.47, 0.34), "mid": Vector3(0.15, 0.32, 0.32),
		"deep": Vector3(0.07, 0.19, 0.21), "clar": 0.35, "foam": 0.5, "rough": 0.5, "refl": 0.9},
	# Snow ground: steel grey-green (every pack)
	"steel": {"bed": Vector3(0.62, 0.64, 0.60), "clear": Vector3(0.36, 0.52, 0.52), "mid": Vector3(0.22, 0.36, 0.42),
		"deep": Vector3(0.12, 0.21, 0.29), "clar": 0.7, "foam": 1.1, "rough": 1.1, "refl": 1.0},
}

## Regions (West) whose water is the Main's: greener, less clear than the islands'.
const WEST_MAIN_AREAS := ["Mexico", "Yucatan", "Central America", "Spanish Main", "Gulf Coast", "Texas", "Florida"]
## Mangrove coasts and river mouths: sheltered, silty water (West regions by key).
const WEST_SILTY := ["bluefields", "tampico", "new_orleans", "atakapa", "belize", "karankawa", "mompox", "tamaulipas"]
## Rome's Atlantic and northern coasts (region keys): colder, greyer, rougher.
const ROME_NORTH := ["lusitania", "gallaecia", "baetica", "cisalpina", "venetia", "arverni", "allobroges"]
## Rocky, cliff-bound shores of the Mediterranean (dark, deep colour close in).
const ROME_ROCKY := ["sardinia", "corsica", "bruttium", "epirus", "illyria", "aetolia", "achaea", "laconia", "attica"]


## The palette key for a battle. `pack` "west" / "rome"; `ground` the ground palette id (GroundPalette); `kind` SEA / RIVER / LAKE;
## `region_key` and `area` from the campaign region when the battle has one ("" when it has not); `snow` true under snow cover.
static func choose(pack: String, ground: int, kind: int, region_key := "", area := "", snow := false) -> String:
	if snow:
		return "steel"
	if pack == "west":
		if kind == LAKE:
			return "w_lake"
		if kind == RIVER:
			return "w_river"
		if region_key in WEST_SILTY:
			return "w_silty"
		if area in WEST_MAIN_AREAS:
			return "w_main"
		if area == "" and (ground == 1 or ground == 2):
			return "w_main"   # (no campaign cell, a land battle: dry and arid ground is the Main's coast, green the islands')
		return "w_island"
	if kind == RIVER or kind == LAKE:
		return "r_river"
	if region_key in ROME_NORTH or (region_key == "" and ground == 3):
		return "r_north"
	if region_key in ROME_ROCKY or (region_key == "" and ground == 4):
		return "r_rocky"
	return "r_med"


## The palette dictionary for a key (a copy-free read).
static func get_pal(key: String) -> Dictionary:
	return PAL[key] if PAL.has(key) else PAL["r_med"]


## The six depth stops of the sea shader (sea_water_body.gdshaderinc: c_sand at the shore, c_shal about 2 m, c_tq 7 m, c_mid 22 m, c_blue
## the shelf, c_deep the abyss) from a palette: the bed, then the clear tone, then the mid and deep tones between.
static func sea_stops(p: Dictionary) -> Dictionary:
	var bed: Vector3 = p["bed"]
	var cl: Vector3 = p["clear"]
	var mid: Vector3 = p["mid"]
	var deep: Vector3 = p["deep"]
	return {"c_sand": bed, "c_shal": cl, "c_tq": cl.lerp(mid, 0.5), "c_mid": mid, "c_blue": mid.lerp(deep, 0.55), "c_deep": deep}


## The sky a calm water throws back, from a Weather.spec: clear blue, overcast grey, storm slate (RGB), and the overcast share 0..1.
static func sky_of(spec: Dictionary) -> Vector4:
	var veil: Color = spec.get("veil", Color(0.8, 0.82, 0.86, 0.0))
	var k := 0.0
	match str(spec.get("kind", "clear")):
		"overcast", "fog":
			k = 0.55
		"drizzle", "lightsnow":
			k = 0.65
		"rain", "snow":
			k = 0.8
		"downpour", "blizzard", "storm", "tempest":
			k = 1.0
	var clear := Vector3(0.56, 0.74, 0.96)
	var grey := Vector3(veil.r, veil.g, veil.b) * 0.92 if k > 0.0 else clear
	if str(spec.get("kind", "")) in ["storm", "tempest"]:
		grey = Vector3(0.20, 0.23, 0.31)
	var s := clear.lerp(grey, k)
	return Vector4(s.x, s.y, s.z, k)


## Sets the sea shader's palette uniforms (the canvas twin and the spatial twin take the same).
static func apply_sea(mat: ShaderMaterial, key: String) -> void:
	var p := get_pal(key)
	var st := sea_stops(p)
	for k in st:
		mat.set_shader_parameter(k, st[k])
	mat.set_shader_parameter("wl_par", Vector4(float(p["clar"]), float(p["foam"]), float(p["rough"]), float(p["refl"])))


## Sets the weather's sky on a water material (the sea shader's or the ground's).
static func apply_sky(mat: ShaderMaterial, spec: Dictionary) -> void:
	var s := sky_of(spec)
	mat.set_shader_parameter("wl_sky", Vector3(s.x, s.y, s.z))
	mat.set_shader_parameter("wl_ovc", s.w)


## Sets the ground shader's water uniforms for the land battle (rivers, the sea at a coast, a lake).
static func apply_land(mat: ShaderMaterial, key: String) -> void:
	var p := get_pal(key)
	mat.set_shader_parameter("wl_bed", p["bed"])
	mat.set_shader_parameter("wl_clear", p["clear"])
	mat.set_shader_parameter("wl_mid", p["mid"])
	mat.set_shader_parameter("wl_deep", p["deep"])
	mat.set_shader_parameter("wl_par", Vector4(float(p["clar"]), float(p["foam"]), float(p["rough"]), float(p["refl"])))
	var m: Vector3 = p["mid"]
	mat.set_shader_parameter("sea_col", m.lerp(p["clear"], 0.35))   # (read by game/impacts3d.gd for the splashes' water and spray)
