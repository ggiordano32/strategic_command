extends SceneTree
## Tap probe along every drawn coast (2026-11-25): points a few px to either side of the drawn coastline (the land and
## island polygons of MapGeo) run through FleetTap.plan: a point on drawn water must give a sea target, a point on drawn
## land (loaded fleet) a land target. Prints the miss counts; --assert exits 1 on any miss.
##   godot --headless --script res://tests/coast_tap_probe.gd -- --pack=west [--off=4] [--step=10] [--assert] [--list=20]
const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const FleetTap := preload("res://game/campaign/fleet_tap.gd")

const LAND_NEAR := 4.0    # cells: farther than this from any passable land cell, a land tap has no target to give
const WATER_NEAR := 5.0   # cells: farther than this from any open-sea cell (a lagoon), a water tap has no target


func _init() -> void:
	var pack := "west"
	var off := 4.0
	var step := 10.0
	var asrt := false
	var listn := 10
	var tap_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		elif a.begins_with("--off="):
			off = float(a.get_slice("=", 1))
		elif a.begins_with("--step="):
			step = float(a.get_slice("=", 1))
		elif a.begins_with("--list="):
			listn = int(a.get_slice("=", 1))
		elif a.begins_with("--tap="):
			tap_path = a.get_slice("=", 1)
		elif a == "--assert":
			asrt = true
	CData.use_pack(pack)
	Geo.use_pack(pack)
	var res := run(off, step, tap_path)
	print("%s coast taps (%.0f px either side, every %.0f px): %d water probes, %d water misses; %d land probes, %d land misses (%d water, %d land probes with no valid target within reach, not counted)" % [pack, off, step, res["wn"], res["wmiss"], res["ln"], res["lmiss"], res["wnone"], res["lnone"]])
	var rows: Array = res["rows"]
	for i in mini(listn, rows.size()):
		print("  miss: " + str(rows[i]))
	quit(1 if asrt and (int(res["wmiss"]) + int(res["lmiss"])) > 0 else 0)


static func run(off: float, step: float, tap_path: String = "") -> Dictionary:
	var tapper = load(tap_path) if tap_path != "" else FleetTap
	var polys: Array = Geo.lands() + Geo.islands()
	var wn := 0
	var wmiss := 0
	var ln := 0
	var lmiss := 0
	var lnone := 0
	var wnone := 0
	var rows: Array = []
	var size: Vector2 = Geo.SIZE
	for poly in polys:
		var pp: PackedVector2Array = poly
		for i in pp.size():
			var a := pp[i]
			var b := pp[(i + 1) % pp.size()]
			var seglen := a.distance_to(b)
			if seglen < 0.01:
				continue
			var dir := (b - a) / seglen
			var nrm := Vector2(-dir.y, dir.x)
			var t := step * 0.5
			while t < seglen:
				var q := a + dir * t
				t += step
				for sgn in [-1.0, 1.0]:
					var p: Vector2 = q + nrm * off * sgn
					if p.x < 2.0 or p.y < 2.0 or p.x > size.x - 2.0 or p.y > size.y - 2.0:
						continue
					var land := Geo.on_land(p)
					if land == Geo.on_land(q + nrm * off * -sgn):
						continue   # another polygon covers one side: not a coastline here
					if land:
						ln += 1
						var pl: Dictionary = tapper.plan(p, true)
						if str(pl["kind"]) != "land":
							# (no passable land cell within LAND_NEAR cells of the point: an unclaimed shore has no land target to give)
							if FleetTap.nearest(p, LAND_NEAR, func(c: int) -> bool: return not CFleet.is_sea(c) and CGrid.passable(c)) < 0:
								lnone += 1
								continue
							lmiss += 1
							rows.append("land %s -> %s cell %s" % [str(p), str(pl["kind"]), str(pl["cell"])])
					else:
						wn += 1
						var pw: Dictionary = tapper.plan(p, false)
						if str(pw["kind"]) != "sea" or not CFleet.is_sea(int(pw["cell"])):
							if FleetTap.nearest(p, WATER_NEAR, func(c: int) -> bool: return CFleet.is_sea(c)) < 0:
								wnone += 1
								continue
							wmiss += 1
							rows.append("water %s -> %s cell %s" % [str(p), str(pw["kind"]), str(pw["cell"])])
	return {"lnone": lnone, "wnone": wnone, "wn": wn, "wmiss": wmiss, "ln": ln, "lmiss": lmiss, "rows": rows}
