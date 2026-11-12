extends SceneTree
## godot --headless --script res://tools/grid_audit_run.gd -- --pack=west [--out=path.md] [--soft]
## Prints the grid-against-painting audit (tools/grid_audit.gd) for a pack.
const Audit := preload("res://tools/grid_audit.gd")
const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const Geo := preload("res://game/campaign/map_geo.gd")


func _init() -> void:
	var pack := "rome"
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			out = a.get_slice("=", 1)
	CData.use_pack(pack)
	Geo.use_pack(pack)
	var pm := Audit.painted_mask()
	var st := Audit.cell_stats(pm)
	var mm := Audit.mismatches(st)
	var w := CGrid.width()
	var hard := 0
	for m in mm:
		hard += int(m[3])
	var lines: Array = []
	lines.append("## %s: %d x %d cells, %d centre mismatches, %d hard (land_pct >= %d)" % [pack, w, CGrid.height(), mm.size(), hard, Audit.HARD])
	for hard_only in [true, false]:
		lines.append("")
		lines.append("### %s clusters (cells, kind, nearest, bbox x0 y0 x1 y1, hard cells)" % ("hard" if hard_only else "all"))
		var cl := Audit.clusters(mm, hard_only)
		for c in cl.slice(0, 40):
			lines.append("- %d %s near %s bbox %s hard %d first cells %s" % [c["cells"].size(), c["kind"], c["name"], str(c["bbox"]), c["hard"], _xy(c["cells"], w)])
		lines.append("(%d clusters)" % cl.size())
	var rm := Audit.region_mismatches()
	lines.append("")
	lines.append("### region borders: %d land cells more than a cell from their region's painted territory" % rm.size())
	for row in rm.slice(0, 40):
		lines.append("- cell %d,%d grid %s, painted %s, %d px from its territory" % [int(row[0]) % w, int(row[0]) / w, CData.REGIONS[int(row[1])]["key"], CData.REGIONS[int(row[2])]["key"] if int(row[2]) >= 0 else "none", int(row[3])])
	var pr := Audit.ports_report()
	lines.append("")
	lines.append("### ports and lanes: %d problems" % (pr["problems"] as Array).size())
	for pb in pr["problems"]:
		lines.append("- PROBLEM " + str(pb))
	for row in pr["regions"]:
		lines.append("region %s" % str(row))
	for row in pr["lanes"]:
		lines.append("lane %s" % str(row))
	for row in pr["exits"]:
		lines.append("exit %s" % str(row))
	print("\n".join(lines))
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
	quit(0)


func _xy(cells: Array, w: int) -> String:
	var s: Array = []
	for c in cells.slice(0, 8):
		s.append("%d,%d" % [int(c) % w, int(c) / w])
	return " ".join(s)
