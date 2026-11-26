extends SceneTree
## Per key: the far figure's bounding height (all vertices), the plain groups' height (what the last tier used), the last tier's height.
const F := preload("res://game/figures3d.gd")


func _initialize() -> void:
	var worst := 1.0
	var worst_k := ""
	for key in F.unit_keys():
		var inf: Dictionary = F.info(key)
		var surf: Array = inf.get("lods", [inf["near"], inf["far"]]) if inf.has("far") else []
		if surf.is_empty():
			continue
		var arr: Array = F._pack.surface_get_arrays(int(surf[surf.size() - 1]))
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var zmax := -1e9
		var zmin := 1e9
		for p in v:
			zmax = maxf(zmax, p.z)
			zmin = minf(zmin, p.z)
		var t: Array = F.tiny_arrays(arr)
		var tv: PackedVector3Array = t[Mesh.ARRAY_VERTEX]
		var tz := 0.0
		var tz0 := 1e9
		for p in tv:
			tz = maxf(tz, p.z)
			tz0 = minf(tz0, p.z)
		var r := (tz - tz0) / (zmax - zmin) if tv.size() > 0 else 0.0
		print("KEY %s far z %.3f..%.3f (h %.3f) tiny %.3f..%.3f ratio %.3f" % [key, zmin, zmax, zmax - zmin, tz0, tz, r])
		if r < worst:
			worst = r
			worst_k = key
	print("WORST ", worst_k, " ", worst)
	quit()
