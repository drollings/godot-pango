class_name GameConfigPersistence
extends RefCounted

## Atomic JSON payload IO for the unified OS config file (settings + keybindings).
## Owned by GameManager, which keeps the in-memory settings state; this object
## only reads/writes the on-disk payload (temp file + rename, loud on failure).
## A corrupt or newer-version file locks this instance against writes so defaults
## can be used in memory without ever clobbering user data on disk.

## On-disk payload schema version (written as-is for existing saves).
const SCHEMA_VERSION := 1
const CONFIG_SUBDIR := "godot-pango"
const CONFIG_FILENAME := "config.json"
const GRAPHICS_KEY := "graphics"

static func default_config_path() -> String:
	var base := ""
	match OS.get_name():
		"macOS":
			base = OS.get_environment("HOME").path_join("Library/Application Support")
		"Windows":
			base = OS.get_environment("APPDATA")
			if base == "":
				base = OS.get_environment("HOME").path_join("AppData/Roaming")
		"Android":
			base = OS.get_data_dir()
		_:
			var xdg := OS.get_environment("XDG_CONFIG_HOME")
			if xdg != "":
				base = xdg
			else:
				base = OS.get_environment("HOME").path_join(".config")
	if base == "" or base == "/":
		return ProjectSettings.globalize_path("user://" + CONFIG_FILENAME)
	return base.path_join(CONFIG_SUBDIR).path_join(CONFIG_FILENAME)

var config_path: String = ""
var _protected_status: ConfigReadResult.Status = ConfigReadResult.Status.OK
var _protected_reason: String = ""

func _init(p_config_path: String = "") -> void:
	config_path = p_config_path

func is_write_protected() -> bool:
	return _protected_status == ConfigReadResult.Status.CORRUPT or _protected_status == ConfigReadResult.Status.FUTURE_VERSION

func read_result() -> ConfigReadResult:
	var result := ConfigReadResult.new()
	result.path = config_path
	if not FileAccess.file_exists(config_path):
		result.status = ConfigReadResult.Status.MISSING
		result.reason = "config file does not exist"
		return result
	var f := FileAccess.open(config_path, FileAccess.READ)
	if f == null:
		result.status = ConfigReadResult.Status.CORRUPT
		result.reason = "could not open config file for reading"
		_lock(result.status, result.reason)
		push_error("GameConfigPersistence.read_result: %s (%s); using defaults without overwriting" % [result.reason, config_path])
		return result
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		result.status = ConfigReadResult.Status.CORRUPT
		result.reason = "invalid JSON"
		_lock(result.status, result.reason)
		push_error("GameConfigPersistence.read_result: invalid JSON in %s; using defaults without overwriting" % config_path)
		return result
	var payload := parsed as Dictionary
	var version := int(payload.get("version", SCHEMA_VERSION))
	if version > SCHEMA_VERSION:
		result.status = ConfigReadResult.Status.FUTURE_VERSION
		result.reason = "config version %d is newer than supported %d" % [version, SCHEMA_VERSION]
		_lock(result.status, result.reason)
		push_error("GameConfigPersistence.read_result: %s; using defaults without overwriting" % result.reason)
		return result
	result.status = ConfigReadResult.Status.OK
	result.payload = payload
	return result

func _lock(status: ConfigReadResult.Status, reason: String) -> void:
	if _protected_status == ConfigReadResult.Status.OK:
		_protected_status = status
		_protected_reason = reason

## Single read-modify-write merge helper: preserves unknown and sibling sections,
## refuses protected configs, and writes atomically through write_payload().
func update_payload(mutator: Callable) -> bool:
	if is_write_protected():
		push_error("GameConfigPersistence.update_payload: refusing to overwrite protected config %s (%s)" % [config_path, _protected_reason])
		return false
	var result := read_result()
	if not result.allows_write():
		return false
	var payload: Dictionary = result.payload.duplicate(true)
	var updated: Variant = mutator.call(payload)
	if updated is Dictionary:
		payload = updated as Dictionary
	return write_payload(payload)

func write_payload(payload: Dictionary) -> bool:
	if is_write_protected():
		push_error("GameConfigPersistence.write_payload: refusing to overwrite protected config %s (%s)" % [config_path, _protected_reason])
		return false
	var out: Dictionary = payload.duplicate(true)
	out["app"] = "pango"
	out["version"] = SCHEMA_VERSION
	var abs_path := ProjectSettings.globalize_path(config_path)
	var dir_path := abs_path.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(dir_path) != OK and not DirAccess.dir_exists_absolute(dir_path):
		push_error("GameConfigPersistence.write_payload: could not create config directory %s" % dir_path)
		return false
	var tmp_path := abs_path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("GameConfigPersistence.write_payload: could not open temp config %s" % tmp_path)
		return false
	var wrote: bool = f.store_string(JSON.stringify(out, "\t", true) + "\n")
	f.close()
	if not wrote:
		DirAccess.remove_absolute(tmp_path)
		push_error("GameConfigPersistence.write_payload: failed writing temp config %s" % tmp_path)
		return false
	# Atomic replace on Unix. On Windows (or if direct rename-over fails with an
	# existing destination) move the original to a backup first and restore it if
	# the replacement cannot be installed.
	var exists := FileAccess.file_exists(abs_path)
	if OS.get_name() != "Windows" or not exists:
		if DirAccess.rename_absolute(tmp_path, abs_path) == OK:
			return true
		if not exists:
			DirAccess.remove_absolute(tmp_path)
			push_error("GameConfigPersistence.write_payload: could not rename %s -> %s" % [tmp_path, abs_path])
			return false
	var bak_path := abs_path + ".bak"
	if FileAccess.file_exists(bak_path):
		DirAccess.remove_absolute(bak_path)
	if DirAccess.rename_absolute(abs_path, bak_path) != OK:
		DirAccess.remove_absolute(tmp_path)
		push_error("GameConfigPersistence.write_payload: could not back up %s" % abs_path)
		return false
	if DirAccess.rename_absolute(tmp_path, abs_path) != OK:
		DirAccess.rename_absolute(bak_path, abs_path)
		DirAccess.remove_absolute(tmp_path)
		push_error("GameConfigPersistence.write_payload: could not install %s (original restored)" % abs_path)
		return false
	DirAccess.remove_absolute(bak_path)
	return true
