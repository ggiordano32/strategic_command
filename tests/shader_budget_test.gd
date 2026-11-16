extends SceneTree
## Texture-unit budget of every shader under game/ (docs/design/art_pipeline.md "Shader texture budget"), headless:
##   godot --headless --script res://tests/shader_budget_test.gd
## A phone's WebGL 2 gives 16 texture units (Adreno 650, Firefox on Android: MAX_TEXTURE_IMAGE_UNITS 16) and Godot's own
## scene shader takes some of them, so a spatial shader may declare at most 14 sampler uniforms and a canvas_item
## shader 15, counted with every #include (recursively). At 16 the program fails to link ("Sampler location or
## component exceeds max allowed") and the ground is not drawn (2026-11-12 to 2026-11-15: terrain3d.gdshader).
## Prints the table, RESULT: PASS / FAIL.
const MAX_SPATIAL := 14
const MAX_CANVAS := 15
const DIR := "res://game"

var _re_uniform := RegEx.new()
var _re_include := RegEx.new()
var _re_type := RegEx.new()
var _re_block := RegEx.new()
var _re_line := RegEx.new()


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var s := f.get_as_text()
	# Comments out: they may hold the text "uniform sampler2D" ("//" inside "res://" is not one).
	s = _re_block.sub(s, "", true)
	return _re_line.sub(s, "", true)


## Sampler uniform names declared by `path` and its includes (each file once).
func _samplers(path: String, seen: Dictionary, names: Array) -> void:
	if seen.has(path):
		return
	seen[path] = true
	var s := _read(path)
	for m in _re_uniform.search_all(s):
		var n := m.get_string(1)
		if not names.has(n):
			names.append(n)
	for m in _re_include.search_all(s):
		_samplers(m.get_string(1), seen, names)


func _initialize() -> void:
	_re_uniform.compile("uniform\\s+(?:(?:lowp|mediump|highp)\\s+)?sampler\\w+\\s+(\\w+)")
	_re_include.compile("#include\\s+\"([^\"]+)\"")
	_re_block.compile("/\\*[\\s\\S]*?\\*/")
	_re_line.compile("(?<!:)//[^\\n]*")
	_re_type.compile("shader_type\\s+(\\w+)")
	var files: Array = []
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".gdshader"):
			files.append(DIR + "/" + f)
	files.sort()
	var ok := true
	print("%-44s %-10s %s" % ["shader", "type", "samplers"])
	for p in files:
		var m := _re_type.search(_read(p))
		var kind := m.get_string(1) if m != null else "?"
		var names: Array = []
		_samplers(p, {}, names)
		var cap := MAX_SPATIAL if kind == "spatial" else (MAX_CANVAS if kind == "canvas_item" else 99)
		var bad := names.size() > cap
		if bad:
			ok = false
		print("%-44s %-10s %2d / %2d%s" % [p.get_file(), kind, names.size(), cap, "   OVER BUDGET" if bad else ""])
	if files.is_empty():
		ok = false
		print("FAIL: no shaders found")
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
