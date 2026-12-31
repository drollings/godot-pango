extends SceneTree

## Dev tool: synchronizes only the managed [input] action blocks of
## project.godot from ActionCatalog defaults, using Godot's own settings
## serialization in a temp file. All other project.godot bytes and the
## audio bus layout are left untouched.
##   godot --headless --path . --script res://tools/generate_project.gd [-- --write|--check] [--out=<path>] [--target=<path>]

const Sync := preload("res://tools/project_input_sync.gd")

var _mode_check: bool = false
var _out_path: String = ""
var _target_path: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_target_path = ProjectSettings.globalize_path("res://project.godot")
	for arg in OS.get_cmdline_user_args():
		var a: String = String(arg)
		if a == "--check":
			_mode_check = true
		elif a == "--write":
			_mode_check = false
		elif a.begins_with("--out="):
			_out_path = a.substr(6)
		elif a.begins_with("--target="):
			_target_path = a.substr(9)
	var managed: Array = Sync.managed_action_names()
	# Snapshot original in-memory input settings to restore afterwards.
	var saved: Dictionary = {}
	for action in managed:
		var setting_name: String = "input/" + String(action)
		if ProjectSettings.has_setting(setting_name):
			saved[setting_name] = ProjectSettings.get_setting(setting_name)
	for action in managed:
		(
			ProjectSettings
			. set_setting(
				"input/" + String(action),
				{
					"deadzone": 0.35,
					"events": ActionCatalog.default_events_for(String(action)),
				}
			)
		)
	var tmp_dir: String = OS.get_temp_dir().path_join("pango-project-sync")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var tmp_path: String = tmp_dir.path_join("project.godot")
	if tmp_path == _target_path:
		push_error("generate_project: temp path must differ from target")
		quit(2)
		return
	var save_err: int = ProjectSettings.save_custom(tmp_path)
	for setting_name in saved:
		ProjectSettings.set_setting(String(setting_name), saved[setting_name])
	if save_err != OK:
		push_error("generate_project: save_custom to temp failed: %d" % save_err)
		quit(2)
		return
	var generated_text: String = FileAccess.get_file_as_string(tmp_path)
	var target_text: String = FileAccess.get_file_as_string(_target_path)
	if target_text.is_empty() and not FileAccess.file_exists(_target_path):
		push_error("generate_project: target missing: " + _target_path)
		quit(2)
		return
	var spliced: String = Sync.splice_project_input_text(target_text, generated_text, managed)
	var retired_present: bool = Sync.has_retired_actions(target_text)
	if _mode_check:
		if spliced != target_text or retired_present:
			print("generate_project --check: DRIFT detected in %s (retired=%s)" % [_target_path, str(retired_present)])
			quit(1)
			return
		print("generate_project --check: project input in sync")
		quit(0)
		return
	var dest: String = _out_path if _out_path != "" else _target_path
	if _out_path != "":
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		var f := FileAccess.open(dest, FileAccess.WRITE)
		if f == null:
			push_error("generate_project: cannot write " + dest)
			quit(2)
			return
		f.store_string(spliced)
		f.close()
		print("generate_project: wrote synchronized input to " + dest)
		quit(0)
		return
	var tmp_write: String = dest + ".tmp-sync"
	var wf := FileAccess.open(tmp_write, FileAccess.WRITE)
	if wf == null:
		push_error("generate_project: cannot open temp write path")
		quit(2)
		return
	wf.store_string(spliced)
	wf.close()
	if DirAccess.rename_absolute(tmp_write, dest) != OK:
		push_error("generate_project: atomic rename failed")
		DirAccess.remove_absolute(tmp_write)
		quit(2)
		return
	print("generate_project: synchronized [input] in " + dest)
	quit(0)
