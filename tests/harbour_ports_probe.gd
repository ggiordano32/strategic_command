extends SceneTree
## Harbour probe: one line a region, in index order: key, site x,y, harbour, dock, beach, the Chebyshev distance
## (in cells) from the beach and from the region's port cell to the site, whether the port cell has open sea beside it.
##   godot --headless --path . --script res://tests/harbour_ports_probe.gd -- --pack=rome|west
## Run in a tree of either grid size; compare the two outputs (the port set must not change with the grid).

const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")


func _xy(c: int) -> String:
	return "%d,%d" % [CGrid.cx(c), CGrid.cy(c)] if c >= 0 else "-1"


func _init() -> void:
	var pack := "rome"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
	CData.use_pack(pack)
	CFleet.ensure()
	for r in CData.region_count():
		var s := CGrid.site(r)
		var b := CFleet.beach(r)
		var p := CGrid.port(r)
		var hb := CFleet.harbour(r)
		print("R %d %s site=%s harbour=%s dock=%s beach=%s dbeach=%s port=%s dport=%s portsea=%d" % [
			r, CData.REGIONS[r]["key"], _xy(s), _xy(hb), _xy(CFleet.dock(r)), _xy(b),
			str(CGrid.cheb(b, s)) if b >= 0 else "-1", _xy(p),
			str(CGrid.cheb(p, s)) if p >= 0 else "-1",
			1 if (p >= 0 and CFleet._sea_next(p) >= 0) else 0])
	quit()
