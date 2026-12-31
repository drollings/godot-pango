class_name GameConfigPersistence
extends RefCounted

## Atomic JSON payload IO for the unified OS config file (settings + keybindings).
## Owned by GameManager, which keeps the in-memory settings state; this object
## only reads/writes the on-disk payload (temp file + rename, loud on failure).

## On-disk payload schema version (written as-is for existing saves).
const SCHEMA_VERSION := 1

var config_path: String = ""

func _init(p_config_path: String = "") -> void:
	config_path = p_config_path

func read_payload() -> Dictionary:
	if FileAccess.file_exists(config_path):
		var f := FileAccess.open(config_path, FileAccess.READ)
		if f != null:
			var raw := f.get_as_text()
			f.close()
			var parsed: Variant = JSON.parse_string(raw)
			if parsed is Dictionary:
				var payload := parsed as Dictionary
				var version := int(payload.get("version", SCHEMA_VERSION))
				if version > SCHEMA_VERSION:
					push_error("GameConfigPersistence.read_payload: config version %d is newer than supported %d; using defaults without overwriting" % [version, SCHEMA_VERSION])
					return {}
				# Older versions migrate in place on the next explicit save (v1: no field changes).
				return payload
			push_error("GameConfigPersistence.read_payload: invalid JSON in %s; using defaults without overwriting" % config_path)
	return {}

func write_payload(payload: Dictionary) -> void:
	payload["app"] = "pango"
	payload["version"] = SCHEMA_VERSION
	var abs_path := ProjectSettings.globalize_path(config_path)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var tmp_path := abs_path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("GameConfigPersistence.write_payload: could not open temp config %s" % tmp_path)
		return
	var wrote: bool = f.store_string(JSON.stringify(payload, "\t", true) + "\n")
	f.close()
	if not wrote:
		DirAccess.remove_absolute(tmp_path)
		push_error("GameConfigPersistence.write_payload: failed writing temp config %s" % tmp_path)
		return
	# Atomic replace: rename over existing file on Unix; remove-then-rename on Windows.
	if OS.get_name() == "Windows" and FileAccess.file_exists(abs_path):
		if DirAccess.remove_absolute(abs_path) != OK:
			push_error("GameConfigPersistence.write_payload: could not replace %s" % abs_path)
			return
	if DirAccess.rename_absolute(tmp_path, abs_path) != OK:
		push_error("GameConfigPersistence.write_payload: could not rename %s -> %s" % [tmp_path, abs_path])
		return
