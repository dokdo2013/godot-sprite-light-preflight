extends SceneTree
## Headless CLI for Sprite Light Preflight.
## Usage:
##   godot --headless --path <project> --script res://addons/sprite_light_preflight/cli.gd -- [paths...] [--format json|text] [--fail-on error|warning|never]
## Exit code: 0 = no issues at or above --fail-on (default error), 1 = issues found, 2 = usage error.

const Core := preload("res://addons/sprite_light_preflight/preflight_core.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var paths: Array = []
	var fmt := "text"
	var fail_on := "error"
	var out_path := ""
	var i := 0
	while i < args.size():
		var a := str(args[i])
		if a == "--format" and i + 1 < args.size():
			fmt = str(args[i + 1]); i += 2; continue
		if a == "--fail-on" and i + 1 < args.size():
			fail_on = str(args[i + 1]); i += 2; continue
		if a == "--out" and i + 1 < args.size():
			out_path = str(args[i + 1]); i += 2; continue
		if a.begins_with("--"):
			i += 1; continue
		paths.append(a)
		i += 1
	if paths.is_empty():
		paths = ["res://"]
	var abs_paths: Array = []
	for p in paths:
		abs_paths.append(_to_abs(str(p)))
	var core = Core.new()
	var report: Dictionary = core.analyze_paths(abs_paths)
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(report, "  "))
			f.close()
	if fmt == "json":
		print("PREFLIGHT_JSON_BEGIN")
		print(JSON.stringify(report, "  "))
		print("PREFLIGHT_JSON_END")
	else:
		_print_text(report)
	var errs: int = int(report["summary"]["errors"])
	var warns: int = int(report["summary"]["warnings"])
	var code := 0
	if fail_on == "error" and errs > 0:
		code = 1
	elif fail_on == "warning" and (errs + warns) > 0:
		code = 1
	quit(code)


func _to_abs(p: String) -> String:
	if p.begins_with("res://"):
		return ProjectSettings.globalize_path(p)
	return p


func _print_text(report: Dictionary) -> void:
	for it in report["issues"]:
		var sev := str(it["severity"]).to_upper()
		print("[%s] %s  %s  (%s)" % [sev, it["code"], it["file"], it["node"]])
		print("        %s" % it["message"])
	var s: Dictionary = report["summary"]
	print("---")
	print("sprite-light-preflight %s (tested on Godot %s): %d error(s), %d warning(s), %d info, %d file(s) scanned" % [
		report["version"], report["godot_tested"], s["errors"], s["warnings"], s["infos"], s["files_scanned"]])
