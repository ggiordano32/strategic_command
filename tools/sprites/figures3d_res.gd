extends SceneTree
## Packs the 3D figures (tools/sprites/export_fig3d.py: <frames>/<unit>.json) into assets/figures3d/<pack>.res (the pattern of
## tools/battlekit/town3d_res.gd): ONE ArrayMesh holding a surface per unit and LOD, named "<unit>/near" and "<unit>/far", each vertex with
## position, face normal, COLOR (the part's fixed colour, white for the team classes), CUSTOM0 (x slot, y class 0 fixed / 1 primary /
## 2 secondary / 3 accent, z metal, w the kit's variety value), CUSTOM1 (the rest-space position again) and UV / UV2.x (the normal again: the card shader's `world_vertex_coords`
## leaves no model-space VERTEX / NORMAL), INDEXED (identical vertices welded, 2026-11-20; "tris" still counts triangles); and the metadata
##   units  unit -> {"lods": [surface, near to far] (two: near, far; three: near, mid, far; "near" / "mid" / "far" name them too), "tris": [a count each], "slots": n, "acts": PackedFloat32Array(2 variants x 12 actions x 4:
##          first row, count, fps, loop), "bay": the melee twin's key or "", "height": m, "tex": the unit's bone texture}
## Each unit's texture is one small RGBAH image (game/figures3d.gd reads it with texelFetch): x = slot * 3 + row of the slot's 3 x 4 matrix,
## y = the action frame's row; each texel (m0 m1 m2 t) of that matrix row.
##   godot --headless --path . --script res://tools/sprites/figures3d_res.gd -- [--frames=DIR] [--pack=west]

const ACTS := ["idle", "walk", "attack", "death", "sidestep", "backstep", "rest", "crouch", "attack2", "fall", "gallop"]
const NACT := 12


func _initialize() -> void:
	var frames := OS.get_environment("HOME") + "/.cache/sc_fig3d/fig"
	var pack := "west"
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--frames="):
			frames = str(a).get_slice("=", 1)
		elif str(a).begins_with("--pack="):
			pack = str(a).get_slice("=", 1)
	var names: Array[String] = []
	for f in DirAccess.get_files_at(frames):
		if f.ends_with(".json"):
			names.append(f.get_basename())
	names.sort()
	var mesh := ArrayMesh.new()
	var units := {}
	var tot_before := 0
	var tot_after := 0
	var vb_unit := []
	var va_unit := []
	for n in names:
		var d = JSON.parse_string(FileAccess.get_file_as_string(frames + "/" + n + ".json"))
		if not (d is Dictionary):
			push_error("figures3d: cannot read " + n)
			continue
		var e := {"tris": [], "slots": (d["slots"] as Array).size(), "bay": str(d["bay"]), "height": float(d["height"]), "kind": int(d.get("kind", 0)), "guard": int(d.get("guard", 0))}
		var nl: int = (d["lods"] as Array).size()
		var lod_names: Array = ["near", "far"] if nl == 2 else ["near", "mid", "far"]
		e["lods"] = []
		for li in nl:
			var l: Dictionary = (d["lods"] as Array)[li]
			var nv: int = (l["s"] as Array).size()
			var v := PackedVector3Array()
			var nm := PackedVector3Array()
			var col := PackedColorArray()
			var cu := PackedFloat32Array()
			var c1 := PackedFloat32Array()
			var uv := PackedVector2Array()
			var uv2 := PackedVector2Array()
			v.resize(nv)
			nm.resize(nv)
			col.resize(nv)
			cu.resize(nv * 4)
			c1.resize(nv * 4)
			uv.resize(nv)
			uv2.resize(nv)
			var lv: Array = l["v"]
			var ln: Array = l["n"]
			var lc: Array = l["c"]
			for q0 in nv:
				# (Blender's triangles run counter-clockwise from outside, Godot's front faces clockwise: the 2nd and 3rd corner swap)
				var q := q0 - q0 % 3 + (0 if q0 % 3 == 0 else (2 if q0 % 3 == 1 else 1))
				v[q0] = Vector3(float(lv[q * 3]), float(lv[q * 3 + 1]), float(lv[q * 3 + 2]))
				nm[q0] = Vector3(float(ln[q * 3]), float(ln[q * 3 + 1]), float(ln[q * 3 + 2])).normalized()
				col[q0] = Color(float(lc[q * 3]), float(lc[q * 3 + 1]), float(lc[q * 3 + 2]), 1.0)
				cu[q0 * 4] = float((l["s"] as Array)[q])
				cu[q0 * 4 + 1] = float((l["k"] as Array)[q])
				cu[q0 * 4 + 2] = float((l["m"] as Array)[q])
				cu[q0 * 4 + 3] = float((l["x"] as Array)[q]) if l.has("x") else 0.0   # (the variety value: fig3d_kit.py PAINT, V_*)
				# (the card shader's rule: world_vertex_coords hands VERTEX and NORMAL in already transformed by the instance's buffer row, which
				# here is the man's data, not a transform: the rest-space position rides in CUSTOM1, the normal in UV and UV2.x)
				c1[q0 * 4] = v[q0].x
				c1[q0 * 4 + 1] = v[q0].y
				c1[q0 * 4 + 2] = v[q0].z
				uv[q0] = Vector2(nm[q0].x, nm[q0].y)
				uv2[q0] = Vector2(nm[q0].z, 0.0)
			# weld identical vertices (position, normal, colour, CUSTOM0 all the same): an index array, the triangle order and winding kept
			var wmap := {}
			var idx := PackedInt32Array()
			var keep := PackedInt32Array()
			for q0 in nv:
				var wk := "%.6f,%.6f,%.6f|%.6f,%.6f,%.6f|%.5f,%.5f,%.5f|%.4f,%.4f,%.4f,%.4f" % [v[q0].x, v[q0].y, v[q0].z, nm[q0].x, nm[q0].y, nm[q0].z, col[q0].r, col[q0].g, col[q0].b, cu[q0 * 4], cu[q0 * 4 + 1], cu[q0 * 4 + 2], cu[q0 * 4 + 3]]
				if not wmap.has(wk):
					wmap[wk] = keep.size()
					keep.append(q0)
				idx.append(int(wmap[wk]))
			var nk := keep.size()
			var v2 := PackedVector3Array()
			var nm2 := PackedVector3Array()
			var col2 := PackedColorArray()
			var cu2 := PackedFloat32Array()
			var c12 := PackedFloat32Array()
			var uvw := PackedVector2Array()
			var uv2w := PackedVector2Array()
			v2.resize(nk)
			nm2.resize(nk)
			col2.resize(nk)
			cu2.resize(nk * 4)
			c12.resize(nk * 4)
			uvw.resize(nk)
			uv2w.resize(nk)
			for k in nk:
				var o := keep[k]
				v2[k] = v[o]
				nm2[k] = nm[o]
				col2[k] = col[o]
				uvw[k] = uv[o]
				uv2w[k] = uv2[o]
				for c in 4:
					cu2[k * 4 + c] = cu[o * 4 + c]
					c12[k * 4 + c] = c1[o * 4 + c]
			v = v2
			nm = nm2
			col = col2
			cu = cu2
			c1 = c12
			uv = uvw
			uv2 = uv2w
			tot_before += nv
			tot_after += nk
			vb_unit.append(nv)
			va_unit.append(nk)
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_INDEX] = idx
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_NORMAL] = nm
			arr[Mesh.ARRAY_COLOR] = col
			arr[Mesh.ARRAY_CUSTOM0] = cu
			arr[Mesh.ARRAY_CUSTOM1] = c1
			arr[Mesh.ARRAY_TEX_UV] = uv
			arr[Mesh.ARRAY_TEX_UV2] = uv2
			var s := mesh.get_surface_count()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
			mesh.surface_set_name(s, "%s/%s" % [n, lod_names[li]])
			e[lod_names[li]] = s
			(e["lods"] as Array).append(s)
			(e["tris"] as Array).append(int(l["tris"]))
		var acts := PackedFloat32Array()
		acts.resize(2 * NACT * 4)
		for a in d["acts"]:
			var k := (int(a["variant"]) * NACT + ACTS.find(str(a["act"]))) * 4
			acts[k] = float(a["first"])
			acts[k + 1] = float(a["count"])
			acts[k + 2] = float(a["fps"])
			acts[k + 3] = float(a["loop"])
		e["acts"] = acts
		var ns: int = e["slots"]
		var rows: Array = d["frames"]
		var f := PackedFloat32Array()
		f.resize(ns * 3 * rows.size() * 4)
		for y in rows.size():
			var r: Array = rows[y]
			for sl in ns:
				for rr in 3:
					for c in 4:
						f[((y * ns + sl) * 3 + rr) * 4 + c] = float(r[sl * 12 + rr * 4 + c])
		var img := Image.create_from_data(ns * 3, rows.size(), false, Image.FORMAT_RGBAF, f.to_byte_array())
		img.convert(Image.FORMAT_RGBAH)
		e["tex"] = ImageTexture.create_from_image(img)
		units[n] = e
		print("FIGV %s before %s after %s" % [n, str(vb_unit), str(va_unit)])
		vb_unit.clear()
		va_unit.clear()
		print("figures3d: %s %s triangles (near to far), %d slots, %d frame rows, texture %dx%d RGBAH" % [n, str(e["tris"]), ns, rows.size(), ns * 3, rows.size()])
	print("FIGV_TOTAL before %d after %d" % [tot_before, tot_after])
	mesh.set_meta("units", units)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/figures3d"))
	var err := ResourceSaver.save(mesh, "res://assets/figures3d/%s.res" % pack, ResourceSaver.FLAG_COMPRESS)
	print("figures3d: %d units saved (%d)" % [units.size(), err])
	quit(0 if err == OK else 1)
