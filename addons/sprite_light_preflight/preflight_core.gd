extends RefCounted
## Sprite Light Preflight - read-only static checks for Godot 4 2D sprite lighting setups.
##
## The analyzer reads .tscn / .tres text files only. It never instantiates scenes,
## never loads project scripts and never writes to the project.
##
## Checks (MVP, tested against Godot 4.8):
##  1. canvas_atlas_region_ignored   - CanvasTexture wraps an AtlasTexture (godotengine/godot#67936)
##  2. canvas_layer_size_mismatch    - diffuse / normal / specular maps differ in pixel size
##  3. atlas_region_out_of_bounds    - AtlasTexture region falls outside the atlas image
##  4. atlas_region_empty            - AtlasTexture region has zero/negative size
##  5. atlas_missing                 - AtlasTexture has no atlas assigned
##  6. atlas_size_unknown            - atlas image size could not be read (skipped bounds check)

const VERSION := "0.1.0"
const TESTED_GODOT := "4.8"
const ISSUE_URL := "https://github.com/godotengine/godot/issues/67936"

var _cache: Dictionary = {}
var _size_cache: Dictionary = {}


func analyze_paths(roots: Array, opts: Dictionary = {}) -> Dictionary:
	var issues: Array = []
	var files: Array = []
	var scan_root := str(opts.get("root_dir", ""))
	for r in roots:
		var p := str(r)
		if DirAccess.dir_exists_absolute(p):
			_collect(p, files)
		elif FileAccess.file_exists(p):
			files.append(p)
	files.sort()
	var scanned := 0
	var binary_skips := 0
	var scene_count := 0
	for f in files:
		var fpath: String = str(f)
		var lower: String = fpath.to_lower()
		if lower.ends_with(".tscn"):
			scene_count += 1
		if lower.ends_with(".res") or lower.ends_with(".scn") or lower.ends_with(".ctex"):
			binary_skips += 1
			continue
		var parsed: Dictionary = _get_parsed(fpath)
		if parsed.is_empty() or parsed.get("binary", false):
			binary_skips += 1
			continue
		scanned += 1
		if lower.ends_with(".tscn"):
			_analyze_scene(parsed, fpath, issues)
		else:
			_analyze_resource(parsed, fpath, issues)
	return {
		"tool": "sprite-light-preflight",
		"version": VERSION,
		"godot_tested": TESTED_GODOT,
		"issues": issues,
		"summary": {
			"files_scanned": scanned,
			"scenes": scene_count,
			"binary_skipped": binary_skips,
			"errors": _count_sev(issues, "error"),
			"warnings": _count_sev(issues, "warning"),
			"infos": _count_sev(issues, "info"),
		},
	}


func _count_sev(issues: Array, sev: String) -> int:
	var n := 0
	for it in issues:
		if it.get("severity", "") == sev:
			n += 1
	return n


func _collect(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name.begins_with("."):
			name = d.get_next()
			continue
		var full := dir.path_join(name)
		if d.current_is_dir():
			_collect(full, out)
		else:
			var lower := name.to_lower()
			if lower.ends_with(".tscn") or lower.ends_with(".tres"):
				out.append(full)
		name = d.get_next()
	d.list_dir_end()


# ---------------------------------------------------------------------------
# Text parsing (.tscn / .tres)
# ---------------------------------------------------------------------------

func _get_parsed(path: String) -> Dictionary:
	var key := path.simplify_path()
	if _cache.has(key):
		return _cache[key]
	var parsed := _parse_text(abs_path(key))
	_cache[key] = parsed
	return parsed


func abs_path(p: String) -> String:
	return p


## Parse an absolute path .tscn/.tres text into a dictionary.
func _parse_text(path: String) -> Dictionary:
	var res := {"ext": {}, "subs": {}, "sub_order": [], "nodes": [], "props": {}, "kind": "", "root_type": "", "binary": false}
	if not FileAccess.file_exists(path):
		return res
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return res
	var txt := f.get_as_text()
	f.close()
	if txt == "" or txt.begins_with("\u0000"):
		res["binary"] = true
		return res
	var lines := txt.split("\n")
	var cur := "none"
	var cur_id := ""
	var cur_node: Dictionary = {}
	var i := 0
	while i < lines.size():
		var line := lines[i].strip_edges()
		i += 1
		if line.begins_with("[") and line.ends_with("]"):
			var head := line.substr(1, line.length() - 2)
			var tname := head.get_slice(" ", 0).strip_edges()
			if tname == "gd_scene":
				res["kind"] = "scene"
				cur = "none"
			elif tname == "gd_resource":
				res["kind"] = "resource"
				var attrs := _parse_attrs(head)
				res["root_type"] = attrs.get("type", "")
				cur = "root"
			elif tname == "ext_resource":
				var attrs := _parse_attrs(head)
				res["ext"][attrs.get("id", "")] = {"type": attrs.get("type", ""), "path": attrs.get("path", "")}
				cur = "none"
			elif tname == "sub_resource":
				var attrs := _parse_attrs(head)
				cur_id = attrs.get("id", "")
				res["subs"][cur_id] = {"type": attrs.get("type", ""), "props": {}}
				res["sub_order"].append(cur_id)
				cur = "sub"
			elif tname == "node":
				var attrs := _parse_attrs(head)
				cur_node = {"name": attrs.get("name", ""), "type": attrs.get("type", ""), "parent": attrs.get("parent", ""), "props": {}}
				res["nodes"].append(cur_node)
				cur = "node"
				cur_id = ""
			else:
				cur = "none"
			continue
		if line == "" or line.begins_with(";"):
			continue
		var eq := line.find("=")
		if eq <= 0:
			continue
		var key := line.substr(0, eq).strip_edges()
		var val := line.substr(eq + 1).strip_edges()
		while _unbalanced(val) and i < lines.size():
			val += "\n" + lines[i].strip_edges()
			i += 1
		match cur:
			"root":
				res["props"][key] = val
			"sub":
				res["subs"][cur_id]["props"][key] = val
			"node":
				cur_node["props"][key] = val
			_:
				pass
	return res


func _parse_attrs(head: String) -> Dictionary:
	var out := {}
	var i := 0
	var n := head.length()
	while i < n:
		# skip to key
		while i < n and (head[i] == " " or head[i] == "\t"):
			i += 1
		var ks := i
		while i < n and head[i] != "=" and head[i] != " " and head[i] != "\t":
			i += 1
		var key := head.substr(ks, i - ks)
		if key == "":
			i += 1
			continue
		if i < n and head[i] == "=":
			i += 1
			if i < n and head[i] == "\"":
				i += 1
				var vs := i
				while i < n and head[i] != "\"":
					i += 1
				out[key] = head.substr(vs, i - vs)
				i += 1
			else:
				var vs2 := i
				while i < n and head[i] != " " and head[i] != "\t":
					i += 1
				out[key] = head.substr(vs2, i - vs2)
		else:
			out[key] = "true"
	return out


func _unbalanced(val: String) -> bool:
	var depth := 0
	var in_str := false
	var esc := false
	for ch in val:
		if in_str:
			if esc:
				esc = false
			elif ch == "\\":
				esc = true
			elif ch == "\"":
				in_str = false
			continue
		match ch:
			"\"":
				in_str = true
			"(", "{", "[":
				depth += 1
			")", "}", "]":
				depth -= 1
	return depth > 0 or in_str


# ---------------------------------------------------------------------------
# Reference helpers
# ---------------------------------------------------------------------------

## "SubResource(\"id\")" -> "sub:id" ; "ExtResource(\"id\")" -> "ext:id" ; else ""
func _ref_of(raw: String) -> String:
	var s := str(raw).strip_edges()
	if s.begins_with("SubResource(\"") and s.ends_with("\")"):
		return "sub:" + s.substr(13, s.length() - 15)
	if s.begins_with("ExtResource(\"") and s.ends_with("\")"):
		return "ext:" + s.substr(13, s.length() - 15)
	return ""


func _parse_rect(raw: String) -> Rect2:
	var s := str(raw).strip_edges()
	if not s.begins_with("Rect2"):
		return Rect2()
	var lp := s.find("(")
	var rp := s.rfind(")")
	if lp < 0 or rp < 0:
		return Rect2()
	var inner := s.substr(lp + 1, rp - lp - 1)
	var parts := inner.split(",")
	if parts.size() == 4:
		return Rect2(
			parts[0].strip_edges().to_float(),
			parts[1].strip_edges().to_float(),
			parts[2].strip_edges().to_float(),
			parts[3].strip_edges().to_float())
	if parts.size() == 2:
		# Rect2(Vector2(x,y), Vector2(w,h))
		var p := _parse_vec2(parts[0])
		var sz := _parse_vec2(parts[1])
		return Rect2(p.x, p.y, sz.x, sz.y)
	return Rect2()


func _parse_vec2(raw: String) -> Vector2:
	var s := str(raw).strip_edges()
	var lp := s.find("(")
	var rp := s.rfind(")")
	if lp < 0 or rp < 0:
		return Vector2.ZERO
	var parts := s.substr(lp + 1, rp - lp - 1).split(",")
	if parts.size() >= 2:
		return Vector2(parts[0].strip_edges().to_float(), parts[1].strip_edges().to_float())
	return Vector2.ZERO


func _image_file_size(path: String) -> Vector2i:
	if not (path.to_lower().ends_with(".png") or path.to_lower().ends_with(".jpg") or path.to_lower().ends_with(".jpeg") or path.to_lower().ends_with(".webp")):
		return Vector2i(-1, -1)
	if _size_cache.has(path):
		return _size_cache[path]
	var img := Image.new()
	var err := img.load(path)
	var sz := Vector2i(-1, -1)
	if err == OK:
		sz = Vector2i(img.get_width(), img.get_height())
	_size_cache[path] = sz
	return sz


# ---------------------------------------------------------------------------
# Texture resolution
# ---------------------------------------------------------------------------

func _ext_abs(ext: Dictionary, base_file: String) -> String:
	var p := str(ext.get("path", ""))
	if p.begins_with("res://"):
		# resolve res:// against the scanned project's project.godot root
		var root := _project_root_for(base_file)
		return root.path_join(p.substr(6)).simplify_path()
	return p


func _project_root_for(file: String) -> String:
	var d := file.get_base_dir()
	var guard := 0
	while guard < 60:
		if FileAccess.file_exists(d.path_join("project.godot")):
			return d
		var up := d.get_base_dir()
		if up == d or up == "":
			break
		d = up
		guard += 1
	return file.get_base_dir()


## Resolve a texture value (SubResource/ExtResource) into an info dictionary.
## Returns {"kind": "canvas"|"atlas"|"image"|"unknown", ...}
func _tex_info(raw: String, file: String, depth: int = 0) -> Dictionary:
	var unknown := {"kind": "unknown", "size": Vector2i(-1, -1), "region": Rect2(), "atlas": {}, "props": {}, "sub_id": "", "file": file}
	if depth > 6:
		return unknown
	var ref := _ref_of(raw)
	if ref == "":
		return unknown
	var parsed := _get_parsed(file)
	var is_ext := ref.begins_with("ext:")
	var rid := ref.substr(4)
	var typ := ""
	var props: Dictionary = {}
	if is_ext:
		if not parsed.get("ext", {}).has(rid):
			return unknown
		var ext: Dictionary = parsed["ext"][rid]
		typ = str(ext.get("type", ""))
		var abs := _ext_abs(ext, file)
		var lower := abs.to_lower()
		if lower.ends_with(".tscn") or lower.ends_with(".tres"):
			var np := _get_parsed(abs)
			if np.is_empty() or np.get("binary", false):
				return unknown
			var info := {"kind": "unknown", "size": Vector2i(-1, -1), "region": Rect2(), "atlas": {}, "props": np.get("props", {}), "sub_id": "", "file": abs, "type": np.get("root_type", typ), "ext_path": abs}
			if str(np.get("root_type", "")) == "AtlasTexture":
				info["kind"] = "atlas"
				info["region"] = _parse_rect(info["props"].get("region", ""))
				info["atlas_raw"] = info["props"].get("atlas", "")
				info["atlas"] = _tex_info(info["props"].get("atlas", ""), abs, depth + 1)
			elif str(np.get("root_type", "")) == "CanvasTexture":
				info["kind"] = "canvas"
			else:
				info["kind"] = "image"
				# unknown size for external resource other than images
			return info
		# image files and binary resources
		var sz := _image_file_size(abs)
		return {"kind": "image", "size": sz, "region": Rect2(), "atlas": {}, "props": {}, "sub_id": "", "file": abs, "type": typ, "ext_path": abs}
	# sub resource in the same file
	if not parsed.get("subs", {}).has(rid):
		return unknown
	var sub: Dictionary = parsed["subs"][rid]
	typ = str(sub.get("type", ""))
	props = sub.get("props", {})
	if typ == "AtlasTexture":
		var info := {"kind": "atlas", "size": Vector2i(-1, -1), "region": _parse_rect(props.get("region", "")), "atlas": {}, "props": props, "sub_id": rid, "file": file, "type": typ}
		info["atlas_raw"] = props.get("atlas", "")
		info["atlas"] = _tex_info(props.get("atlas", ""), file, depth + 1)
		# an AtlasTexture's own size equals its region size
		info["size"] = Vector2i(int(info["region"].size.x), int(info["region"].size.y))
		return info
	if typ == "CanvasTexture":
		return {"kind": "canvas", "size": Vector2i(-1, -1), "region": Rect2(), "atlas": {}, "props": props, "sub_id": rid, "file": file, "type": typ}
	if typ == "ImageTexture":
		var img_ref := _ref_of(props.get("image", ""))
		var sz := Vector2i(-1, -1)
		if img_ref.begins_with("sub:"):
			var sid := img_ref.substr(4)
			if parsed["subs"].has(sid):
				var ip: Dictionary = parsed["subs"][sid].get("props", {})
				if ip.has("width") and ip.has("height"):
					sz = Vector2i(int(str(ip["width"]).to_int()), int(str(ip["height"]).to_int()))
		return {"kind": "image", "size": sz, "region": Rect2(), "atlas": {}, "props": props, "sub_id": rid, "file": file, "type": typ}
	return {"kind": "unknown", "size": Vector2i(-1, -1), "region": Rect2(), "atlas": {}, "props": props, "sub_id": rid, "file": file, "type": typ}


# ---------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------

func _issue(severity: String, code: String, file: String, node: String, message: String, detail: Dictionary) -> Dictionary:
	return {"severity": severity, "code": code, "file": file, "node": node, "message": message, "detail": detail}


func _analyze_scene(parsed: Dictionary, file: String, issues: Array) -> void:
	for node in parsed.get("nodes", []):
		var props: Dictionary = node.get("props", {})
		if props.has("texture"):
			_check_texture_use(str(props.get("texture", "")), file, str(node.get("name", "")), props, issues)


func _analyze_resource(parsed: Dictionary, file: String, issues: Array) -> void:
	# Stand-alone resource files: check CanvasTexture root / AtlasTexture root for structural problems.
	var rt := str(parsed.get("root_type", ""))
	var props: Dictionary = parsed.get("props", {})
	if rt == "CanvasTexture":
		_check_layers(props, file, "", {}, issues)
	elif rt == "AtlasTexture":
		_check_atlas(props, file, "", issues)


func _check_texture_use(raw: String, file: String, node_name: String, node_props: Dictionary, issues: Array) -> void:
	var info := _tex_info(raw, file)
	if info["kind"] == "canvas":
		_check_layers(info["props"], info.get("file", file), node_name, node_props, issues)
	elif info["kind"] == "atlas":
		_check_atlas(info["props"], info.get("file", file), node_name, issues, info)


func _node_region_rect(node_props: Dictionary) -> Dictionary:
	var enabled := str(node_props.get("region_enabled", "false")).strip_edges() == "true"
	var rect := _parse_rect(node_props.get("region_rect", "")) if node_props.has("region_rect") else Rect2()
	return {"enabled": enabled, "rect": rect}


func _check_layers(ct_props: Dictionary, file: String, node_name: String, node_props: Dictionary, issues: Array) -> void:
	var layers := ["diffuse_texture", "normal_texture", "specular_texture"]
	var sizes := {}
	for layer in layers:
		if not ct_props.has(layer):
			continue
		var info := _tex_info(str(ct_props[layer]), file)
		if info["kind"] == "atlas":
			_check_atlas(info["props"], info.get("file", file), node_name, issues, info)
			var reg := _node_region_rect(node_props)
			var atlas_region: Rect2 = info["region"]
			var masked: bool = reg["enabled"] and _rect_equal(reg["rect"], atlas_region)
			if masked:
				issues.append(_issue("info", "canvas_atlas_region_ignored_masked", file, node_name,
					"CanvasTexture %s is an AtlasTexture, but this node sets region_enabled/region_rect to the same region, which works around godot#67936." % layer,
					{"layer": layer, "region": _rect_dict(atlas_region), "issue": ISSUE_URL}))
			else:
				issues.append(_issue("error", "canvas_atlas_region_ignored", file, node_name,
					"CanvasTexture %s is an AtlasTexture. Godot ignores the atlas region in this setup (godotengine/godot#67936), so the whole atlas is drawn instead of the frame. Use Sprite2D.region_rect or a plain ImageTexture." % layer,
					{"layer": layer, "region": _rect_dict(atlas_region), "issue": ISSUE_URL}))
		var sz: Vector2i = info.get("size", Vector2i(-1, -1))
		if sz.x > 0 and sz.y > 0:
			sizes[layer] = sz
	# pairwise size comparison against diffuse (and each other)
	var known_keys: Array = sizes.keys()
	for i in range(known_keys.size()):
		for j in range(i + 1, known_keys.size()):
			var a: String = known_keys[i]
			var b: String = known_keys[j]
			if sizes[a] != sizes[b]:
				issues.append(_issue("error", "canvas_layer_size_mismatch", file, node_name,
					"CanvasTexture %s is %dx%d but %s is %dx%d. Normal/specular maps must match the diffuse map size." % [a, sizes[a].x, sizes[a].y, b, sizes[b].x, sizes[b].y],
					{"layer_a": a, "size_a": [sizes[a].x, sizes[a].y], "layer_b": b, "size_b": [sizes[b].x, sizes[b].y]}))


func _rect_equal(a: Rect2, b: Rect2) -> bool:
	return int(a.position.x) == int(b.position.x) and int(a.position.y) == int(b.position.y) and int(a.size.x) == int(b.size.x) and int(a.size.y) == int(b.size.y)


func _rect_dict(r: Rect2) -> Dictionary:
	return {"x": r.position.x, "y": r.position.y, "w": r.size.x, "h": r.size.y}


func _check_atlas(at_props: Dictionary, file: String, node_name: String, issues: Array, pre_info: Dictionary = {}) -> void:
	var region := _parse_rect(at_props.get("region", ""))
	var atlas_raw := str(at_props.get("atlas", "")).strip_edges()
	var atlas_abs := ""
	var atlas_size := Vector2i(-1, -1)
	if atlas_raw == "":
		issues.append(_issue("error", "atlas_missing", file, node_name, "AtlasTexture has no atlas assigned.", {"region": _rect_dict(region)}))
		return
	# find atlas image size
	var info := _tex_info(atlas_raw, file)
	if info["kind"] == "image":
		atlas_abs = str(info.get("ext_path", info.get("file", "")))
		atlas_size = info.get("size", Vector2i(-1, -1))
	if region.size.x <= 0.0 or region.size.y <= 0.0:
		issues.append(_issue("error", "atlas_region_empty", file, node_name, "AtlasTexture region has zero or negative size, so nothing is drawn.",
			{"region": _rect_dict(region), "atlas": atlas_abs}))
		return
	if atlas_size.x <= 0 or atlas_size.y <= 0:
		issues.append(_issue("warning", "atlas_size_unknown", file, node_name, "Could not read the atlas image size, so the region bounds check was skipped.",
			{"region": _rect_dict(region), "atlas": atlas_abs}))
		return
	var rx := int(region.position.x)
	var ry := int(region.position.y)
	var rw := int(region.size.x)
	var rh := int(region.size.y)
	if rx < 0 or ry < 0 or rx + rw > atlas_size.x or ry + rh > atlas_size.y:
		issues.append(_issue("error", "atlas_region_out_of_bounds", file, node_name,
			"AtlasTexture region (%d, %d, %d, %d) extends outside the %dx%d atlas." % [rx, ry, rw, rh, atlas_size.x, atlas_size.y],
			{"region": _rect_dict(region), "atlas": atlas_abs, "atlas_size": [atlas_size.x, atlas_size.y]}))
