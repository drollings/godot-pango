class_name GameConfigPersistence
extends RefCounted

## Atomic JSON payload IO for the unified OS config file (settings + keybindings).
## Owned by GameManager, which keeps the in-memory settings state; this object
## only reads/writes the on-disk payload (unique temp file + rename, loud on
## failure). A corrupt, newer-version, or unreadable file locks this instance
## against writes so defaults can be used in memory without clobbering data.
##
## All read-modify-write transactions serialize on one process-wide Mutex.
## Temp and backup names carry PID plus a counter so concurrent processes
## never share a temp file; truly simultaneous cross-process updates to
## disjoint keys are not linearized (no native OS lock is used), but atomic
## rename prevents torn files.

## On-disk payload schema version (written as-is for existing saves).
const SCHEMA_VERSION := 1
const CONFIG_SUBDIR := "godot-pango"
const CONFIG_FILENAME := "config.json"
const GRAPHICS_KEY := "graphics"

static var _io_mutex := Mutex.new()
static var _temp_counter: int = 0


static func default_config_path() -> String:
	var env: Dictionary = {
		"HOME": OS.get_environment("HOME"),
		"APPDATA": OS.get_environment("APPDATA"),
		"XDG_CONFIG_HOME": OS.get_environment("XDG_CONFIG_HOME"),
	}
	return default_config_path_for(OS.get_name(), env, OS.get_data_dir(), ProjectSettings.globalize_path("user://" + CONFIG_FILENAME))


## Pure OS config-path selection (unit-testable without other OSes).
static func default_config_path_for(os_name: String, env: Dictionary, data_dir: String, user_fallback: String) -> String:
	var base := ""
	match os_name:
		"macOS":
			base = str(env.get("HOME", "")).path_join("Library/Application Support")
		"Windows":
			base = str(env.get("APPDATA", ""))
			if base == "":
				base = str(env.get("HOME", "")).path_join("AppData/Roaming")
		"Android":
			base = data_dir
		_:
			var xdg := str(env.get("XDG_CONFIG_HOME", ""))
			if xdg != "":
				base = xdg
			elif str(env.get("HOME", "")) != "":
				base = str(env.get("HOME", "")).path_join(".config")
			else:
				base = ""
	if base == "" or base == "/":
		return user_fallback
	return base.path_join(CONFIG_SUBDIR).path_join(CONFIG_FILENAME)


var config_path: String = ""
var _protected_status: ConfigReadResult.Status = ConfigReadResult.Status.OK
var _protected_reason: String = ""


func _init(p_config_path: String = "") -> void:
	config_path = p_config_path


func is_write_protected() -> bool:
	return _protected_status == ConfigReadResult.Status.CORRUPT or _protected_status == ConfigReadResult.Status.FUTURE_VERSION or _protected_status == ConfigReadResult.Status.IO_ERROR


func _lock(status: ConfigReadResult.Status, reason: String) -> void:
	if _protected_status == ConfigReadResult.Status.OK:
		_protected_status = status
		_protected_reason = reason


func read_result() -> ConfigReadResult:
	var result := ConfigReadResult.new()
	result.path = config_path
	if not FileAccess.file_exists(config_path):
		if _recover_legacy_backup():
			pass
		elif FileAccess.file_exists(ProjectSettings.globalize_path(config_path) + ".bak"):
			result.status = ConfigReadResult.Status.IO_ERROR
			result.reason = "config backup exists but could not be restored"
			_lock(result.status, result.reason)
			push_error("GameConfigPersistence.read_result: %s (%s)" % [result.reason, config_path])
			return result
		else:
			result.status = ConfigReadResult.Status.MISSING
			result.reason = "config file does not exist"
			return result
	var f := FileAccess.open(config_path, FileAccess.READ)
	if f == null:
		result.status = ConfigReadResult.Status.IO_ERROR
		result.reason = "could not open config file for reading"
		_lock(result.status, result.reason)
		push_error("GameConfigPersistence.read_result: %s (%s); keeping in-memory settings without overwriting" % [result.reason, config_path])
		return result
	var raw := f.get_as_text()
	f.close()
	var parsed_result: ConfigReadResult = ConfigPayloadSchema.parse_payload_text(raw, config_path)
	if parsed_result.status != ConfigReadResult.Status.OK and parsed_result.status != ConfigReadResult.Status.MISSING:
		result.status = parsed_result.status
		result.reason = parsed_result.reason
		_lock(result.status, result.reason)
		push_error("GameConfigPersistence.read_result: %s (%s); using defaults without overwriting" % [result.reason, config_path])
		return result
	result.status = parsed_result.status
	result.payload = parsed_result.payload
	result.reason = parsed_result.reason
	return result


func _recover_legacy_backup() -> bool:
	var abs_path: String = ProjectSettings.globalize_path(config_path)
	var bak_path: String = abs_path + ".bak"
	if not FileAccess.file_exists(bak_path) or FileAccess.file_exists(abs_path):
		return false
	var f := FileAccess.open(bak_path, FileAccess.READ)
	if f == null:
		return false
	var raw := f.get_as_text()
	f.close()
	var parsed_result: ConfigReadResult = ConfigPayloadSchema.parse_payload_text(raw, config_path)
	if parsed_result.status != ConfigReadResult.Status.OK:
		return false
	return DirAccess.rename_absolute(bak_path, abs_path) == OK


## Single read-modify-write merge helper: preserves unknown and sibling
## sections, refuses protected configs, writes atomically. Serialized on
## the process-wide mutex; the private locked helper never re-locks.
func update_payload(mutator: Callable) -> bool:
	_io_mutex.lock()
	var ok: bool = _update_payload_locked(mutator)
	_io_mutex.unlock()
	return ok


func _update_payload_locked(mutator: Callable) -> bool:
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
	var envelope: ConfigValueResult = ConfigPayloadSchema.validate_payload_envelope(payload)
	if not envelope.ok or int(envelope.value) > SCHEMA_VERSION:
		push_error("GameConfigPersistence.update_payload: mutator produced an unsupported payload envelope")
		return false
	return _write_new_payload_atomic(payload)


## Compatibility writer: merges incoming top-level keys onto a freshly read
## payload through the same locked transaction (never bypasses protection).
func write_payload(payload: Dictionary) -> bool:
	var incoming: Dictionary = payload.duplicate(true)
	return update_payload(
		func(current: Dictionary) -> void:
			for k in incoming:
				current[k] = incoming[k]
	)


func _write_new_payload_atomic(payload: Dictionary) -> bool:
	var out: Dictionary = payload.duplicate(true)
	out["app"] = "pango"
	out["version"] = SCHEMA_VERSION
	var abs_path := ProjectSettings.globalize_path(config_path)
	var dir_path := abs_path.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(dir_path) != OK and not DirAccess.dir_exists_absolute(dir_path):
		push_error("GameConfigPersistence.write_payload: could not create config directory %s" % dir_path)
		return false
	_temp_counter += 1
	var unique_suffix: String = "%d.%d" % [OS.get_process_id(), _temp_counter]
	var tmp_path: String = abs_path + ".tmp." + unique_suffix
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("GameConfigPersistence.write_payload: could not open temp config %s" % tmp_path)
		return false
	var wrote: bool = f.store_string(JSON.stringify(out, "\t", true) + "\n")
	f.flush()
	f.close()
	if not wrote:
		DirAccess.remove_absolute(tmp_path)
		push_error("GameConfigPersistence.write_payload: failed writing temp config %s" % tmp_path)
		return false
	# Atomic replace on Unix. On Windows (or if direct rename-over fails with an
	# existing destination) move the original to a unique backup first and
	# restore it if the replacement cannot be installed.
	var exists := FileAccess.file_exists(abs_path)
	if OS.get_name() != "Windows" or not exists:
		if DirAccess.rename_absolute(tmp_path, abs_path) == OK:
			return true
		if not exists:
			DirAccess.remove_absolute(tmp_path)
			push_error("GameConfigPersistence.write_payload: could not rename %s -> %s" % [tmp_path, abs_path])
			return false
	var bak_path: String = abs_path + ".bak." + unique_suffix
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
