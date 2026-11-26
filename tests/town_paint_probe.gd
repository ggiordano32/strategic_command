extends SceneTree
## The town ground's cost (windowed): opens a new campaign of a pack and prints, after the towns have settled, the paint's
## stats (texel scale, atlas size, CPU ms recorded, slowest frame while it baked) and the video texture memory.
##   godot --path . --resolution 1600x900 -s tests/town_paint_probe.gd -- --pack=west|rome [--quality=low]
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
var cs
var pack := "west"
var frame := 0
var worst := 0.0
var last := 0
var mem0 := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
	mem0 = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
	FogView.all_seeing = true
	MapView.load_view_pref()
	MapView.set_style("table", false)
	MapView.set_terrain_view(true, false)
	PackView.use_pack(pack)
	var humans: Array = [CData.faction_index("england" if pack == "west" else "rome")]
	var st: Dictionary = CState.new_campaign("Z", 3, humans, {}, [], pack)
	st["humans"] = humans
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "paint_probe")
	root.add_child(cs)
	last = Time.get_ticks_usec()

func _process(_d: float) -> bool:
	frame += 1
	var now := Time.get_ticks_usec()
	if frame > 3:
		worst = maxf(worst, float(now - last) / 1000.0)
	last = now
	if frame == 90:
		var tl = cs.town_layer
		var p = tl._paint
		var mem := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
		var st: Dictionary = p.stats() if p.has_method("stats") else {"px_per_texel": p.px_per_texel, "size": str(p._vp.size), "last_ms": p.last_ms}
		print("PROBE ", pack, " ", st, " worst_frame_ms=", snappedf(worst, 0.1), " tex_mem_MB=", snappedf(float(mem - mem0) / 1048576.0, 0.01), " plan_ms=", snappedf(tl.plan_ms, 0.1))
		quit(0)
	return false
