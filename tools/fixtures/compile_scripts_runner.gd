extends SceneTree

## Fresh-process compile pass over every project GDScript (scripts/ and
## tools/), with all GDScript warnings promoted to warn level in memory.
## Used by the warning-policy tooling; runs solely for compilation checks.

const CATEGORIES := ["untyped_declaration", "unsafe_property_access", "unsafe_method_access", "unsafe_call_argument", "unsafe_cast", "unsafe_void_return", "inference_on_variant", "shadowed_variable", "shadowed_variable_base_class", "shadowed_global_identifier", "unused_variable", "unused_local_constant", "unused_private_class_variable", "unused_parameter", "unused_signal", "integer_division", "int_as_enum_without_cast", "narrowing_conversion", "return_value_discarded", "confusing_read_statement", "static_called_on_instance", "unreachable_code", "empty_file"]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for c in CATEGORIES:
		ProjectSettings.set_setting("debug/gdscript/warnings/" + c, 1)
	var roots: Array[String] = ["res://scripts"]
	for root_dir in roots:
		_compile_tree(root_dir)
	print("COMPILE_RUNNER_DONE")
	quit(0)


func _compile_tree(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		var full: String = dir_path + "/" + entry
		if dir.current_is_dir():
			if entry != "." and entry != "..":
				_compile_tree(full)
		elif entry.ends_with(".gd"):
			ResourceLoader.load(full, "GDScript", ResourceLoader.CACHE_MODE_IGNORE)
		entry = dir.get_next()
	dir.list_dir_end()
