extends SceneTree

## Loads the GDScript files named on the command line (absolute paths) with
## every warning category promoted to warn level, purely so the compiler
## emits its BUILD-time warnings into stdout for the parser tooling.

const CATEGORIES := ["untyped_declaration", "unsafe_property_access", "unsafe_method_access", "unsafe_call_argument", "unsafe_cast", "unsafe_void_return", "inference_on_variant", "shadowed_variable", "shadowed_variable_base_class", "shadowed_global_identifier", "unused_variable", "unused_local_constant", "unused_private_class_variable", "unused_parameter", "unused_signal", "integer_division", "int_as_enum_without_cast", "narrowing_conversion", "return_value_discarded", "confusing_read_statement", "static_called_on_instance", "unreachable_code", "empty_file"]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for c in CATEGORIES:
		ProjectSettings.set_setting("debug/gdscript/warnings/" + c, 1)
	for path in OS.get_cmdline_user_args():
		ResourceLoader.load(str(path), "GDScript", ResourceLoader.CACHE_MODE_IGNORE)
	print("WARNING_PROBE_DONE")
	quit(0)
