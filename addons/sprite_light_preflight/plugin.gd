@tool
extends EditorPlugin
## Read-only editor integration. It only reads .tscn/.tres text and reports issues;
## it never modifies files, never instantiates scenes from the project and never runs
## project scripts.

const Core := preload("res://addons/sprite_light_preflight/preflight_core.gd")

var _core: RefCounted
var _panel: PanelContainer
var _report_label: RichTextLabel
var _run_button: Button
var _last_report: Dictionary = {}


func _enter_tree() -> void:
	_core = Core.new()
	_build_ui()


func _exit_tree() -> void:
	if _panel != null:
		remove_control_from_bottom_panel(_panel)
		_panel.queue_free()
		_panel = null


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "SpriteLightPreflight"
	var vbox := VBoxContainer.new()
	_panel.add_child(vbox)
	var bar := HBoxContainer.new()
	vbox.add_child(bar)
	_run_button = Button.new()
	_run_button.text = "Check Project"
	_run_button.pressed.connect(check_project)
	bar.add_child(_run_button)
	_report_label = RichTextLabel.new()
	_report_label.bbcode_enabled = true
	_report_label.selection_enabled = true
	_report_label.custom_minimum_size = Vector2i(620, 320)
	_report_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_report_label)
	_report_label.text = "Press [b]Check Project[/b] to scan .tscn/.tres files (read-only)."
	add_control_to_bottom_panel(_panel, "Sprite Light Preflight")


func check_project() -> Dictionary:
	var root := ProjectSettings.globalize_path("res://")
	var report: Dictionary = _core.analyze_paths([root])
	_last_report = report
	_show_report(report)
	return report


func _show_report(report: Dictionary) -> void:
	var s: Dictionary = report["summary"]
	var lines: Array = []
	lines.append("[b]Sprite Light Preflight %s[/b] (tested on Godot %s)" % [report["version"], report["godot_tested"]])
	lines.append("%d error(s), %d warning(s), %d info  ·  %d file(s) scanned" % [s["errors"], s["warnings"], s["infos"], s["files_scanned"]])
	lines.append("")
	if report["issues"].is_empty():
		lines.append("No issues found.")
	for it in report["issues"]:
		var color := "#ff6b6b" if it["severity"] == "error" else ("#ffd166" if it["severity"] == "warning" else "#8ecae6")
		lines.append("[color=%s][b][%s][/b] %s[/color]  %s  (%s)" % [color, str(it["severity"]).to_upper(), it["code"], it["file"], it["node"]])
		lines.append("    %s" % it["message"])
	_report_label.text = "\n".join(lines)
