class_name SfxCatalog
extends RefCounted

## Single source of truth for sound identity, stream validation, and mix
## configuration: one spec row per Event ordinal carrying canonical name, file
## stem, explicit files/stream paths, and playback mix values. Mix configs are
## cached per ordinal for allocation-free runtime playback lookups.

enum Event {
	STEP,
	PUSH,
	SHATTER,
	SQUISH,
	PLAYER_HIT,
	ROUND_CLEAR,
	DIAMOND,
	HATCH,
	STUN,
	BUMP,
	CRACK,
	CLINK,
	UI_SELECT,
	TALLY,
	EXTRA_LIFE,
	KICK,
	RUSTLE,
}

const SPECS: Array[Dictionary] = [
	{"id": 0, "name": "STEP", "files": ["step.wav"], "stem": "step", "volume_db_min": -8.0, "volume_db_max": -6.0, "pitch_min": 0.92, "pitch_max": 1.08, "max_polyphony": 2},
	{"id": 1, "name": "PUSH", "files": ["push.wav"], "stem": "push", "volume_db_min": -1.0, "volume_db_max": 1.0, "pitch_min": 0.94, "pitch_max": 1.06, "max_polyphony": 5},
	{"id": 2, "name": "SHATTER", "files": ["shatter_01.wav", "shatter_02.wav"], "stem": "shatter", "volume_db_min": -1.0, "volume_db_max": 1.0, "pitch_min": 0.92, "pitch_max": 1.12, "max_polyphony": 6},
	{"id": 3, "name": "SQUISH", "files": ["squish_01.wav", "squish_02.wav"], "stem": "squish", "volume_db_min": -1.0, "volume_db_max": 0.5, "pitch_min": 0.95, "pitch_max": 1.08, "max_polyphony": 6},
	{"id": 4, "name": "PLAYER_HIT", "files": ["player_hit.wav"], "stem": "player_hit", "volume_db_min": 0.0, "volume_db_max": 1.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2},
	{"id": 5, "name": "ROUND_CLEAR", "files": ["round_clear.wav"], "stem": "round_clear", "volume_db_min": -1.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2},
	{"id": 6, "name": "DIAMOND", "files": ["diamond.wav"], "stem": "diamond", "volume_db_min": -1.0, "volume_db_max": 0.0, "pitch_min": 0.98, "pitch_max": 1.04, "max_polyphony": 3},
	{"id": 7, "name": "HATCH", "files": ["hatch.wav"], "stem": "hatch", "volume_db_min": -4.0, "volume_db_max": -2.0, "pitch_min": 0.95, "pitch_max": 1.08, "max_polyphony": 3},
	{"id": 8, "name": "STUN", "files": ["stun.wav"], "stem": "stun", "volume_db_min": -3.0, "volume_db_max": -1.0, "pitch_min": 0.92, "pitch_max": 1.1, "max_polyphony": 3},
	{"id": 9, "name": "BUMP", "files": ["bump.wav"], "stem": "bump", "volume_db_min": -6.0, "volume_db_max": -3.0, "pitch_min": 0.85, "pitch_max": 1.1, "max_polyphony": 3},
	{"id": 10, "name": "CRACK", "files": ["crack.wav"], "stem": "crack", "volume_db_min": -2.0, "volume_db_max": 0.0, "pitch_min": 0.95, "pitch_max": 1.1, "max_polyphony": 5},
	{"id": 11, "name": "CLINK", "files": ["clink.wav"], "stem": "clink", "volume_db_min": -4.0, "volume_db_max": -2.0, "pitch_min": 0.94, "pitch_max": 1.08, "max_polyphony": 4},
	{"id": 12, "name": "UI_SELECT", "files": ["ui_select.wav"], "stem": "ui_select", "volume_db_min": -2.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 3},
	{"id": 13, "name": "TALLY", "files": ["tally.wav"], "stem": "tally", "volume_db_min": -5.0, "volume_db_max": -3.0, "pitch_min": 0.95, "pitch_max": 1.1, "max_polyphony": 3},
	{"id": 14, "name": "EXTRA_LIFE", "files": ["extra_life.wav"], "stem": "extra_life", "volume_db_min": -1.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2},
	{"id": 15, "name": "KICK", "files": ["kick.wav"], "stem": "kick", "volume_db_min": 0.0, "volume_db_max": 1.5, "pitch_min": 0.95, "pitch_max": 1.05, "max_polyphony": 5},
	{"id": 16, "name": "RUSTLE", "files": ["rustle.wav"], "stem": "rustle", "volume_db_min": -13.0, "volume_db_max": -10.0, "pitch_min": 0.9, "pitch_max": 1.1, "max_polyphony": 3},
]

## Alternate names resolved onto canonical ordinals.
const ALIASES: Dictionary = {
	"PECK": Event.KICK,  ## Peck reuses the crisp kick stream.
}

static var _shared: SfxCatalog = null


static func shared() -> SfxCatalog:
	if _shared == null:
		_shared = SfxCatalog.new(true)
		_shared._is_shared_default = true
	return _shared


static func with_builtins() -> SfxCatalog:
	return SfxCatalog.new(true)


static func validate() -> String:
	return shared().validate_registry()


static func ordinal_of(event_name: String) -> int:
	return shared().ordinal_for_name(event_name)


static func name_for_event(event_ordinal: int) -> String:
	return shared().name_for_ordinal(event_ordinal)


static func stem_for_event(event_ordinal: int) -> String:
	return shared().stem_for_ordinal(event_ordinal)


static func config_for_event(event_ordinal: int) -> Dictionary:
	return shared().config_for_ordinal(event_ordinal)


static func names() -> Array[String]:
	return shared().event_names()


static func stems() -> Array[String]:
	return shared().event_stems()


static func stems_by_ordinal() -> Dictionary:
	return shared().event_stems_by_ordinal()


static func stream_paths_for_spec(spec: Dictionary, sfx_dir: String = "res://assets/sounds/") -> PackedStringArray:
	var out := PackedStringArray()
	var entries: Array = _validated_spec_entries(spec)
	if entries.is_empty():
		return out
	var uses_explicit_paths: bool = spec.has("stream_paths") and spec["stream_paths"] is Array
	var collected: Array[String] = []
	for entry in entries:
		var text: String = str(entry)
		collected.append(text if uses_explicit_paths else sfx_dir + text)
	collected.sort()
	out.append_array(collected)
	return out


static func _raw_spec_entries(spec: Dictionary) -> Array:
	if spec.has("stream_paths") and spec["stream_paths"] is Array:
		return spec["stream_paths"] as Array
	if spec.has("files") and spec["files"] is Array:
		return spec["files"] as Array
	return []


static func _validated_spec_entries(spec: Dictionary) -> Array:
	var entries: Array = _raw_spec_entries(spec)
	if entries.is_empty():
		return []
	var seen: Dictionary = {}
	for entry in entries:
		var text: String = str(entry)
		if text.is_empty() or seen.has(text):
			return []
		seen[text] = true
		if not (text.ends_with(".wav") or text.ends_with(".ogg")):
			return []
	return entries


# --- Instance registry engine (isolated registries for tests/extensions) ---

var _records: Array[Dictionary] = []
var _by_id: Dictionary = {}
var _by_name: Dictionary = {}
var _by_stem: Dictionary = {}
var _ids_in_order: Array[int] = []
var _mix_configs: Dictionary = {}
var _config_dicts: Dictionary = {}
var _is_shared_default: bool = false


func _init(register_builtins: bool = true) -> void:
	if register_builtins:
		_build_from_builtin_rows()


func _build_from_builtin_rows() -> void:
	for row in SPECS:
		var copy: Dictionary = (row as Dictionary).duplicate(true)
		_append_record(copy)
	_is_shared_default = false


func _append_record(record: Dictionary) -> void:
	var rec_id: int = int(record["id"])
	_records.append(record)
	_by_id[rec_id] = record
	_by_name[String(record["name"])] = rec_id
	_by_stem[String(record["stem"])] = rec_id
	_ids_in_order.append(rec_id)
	var mix := (
		SfxMixConfig
		. new(
			float(record["volume_db_min"]) if record.has("volume_db_min") else 0.0,
			float(record["volume_db_max"]) if record.has("volume_db_max") else 0.0,
			float(record["pitch_min"]) if record.has("pitch_min") else 1.0,
			float(record["pitch_max"]) if record.has("pitch_max") else 1.0,
			int(record["max_polyphony"]) if record.has("max_polyphony") else 4,
		)
	)
	_mix_configs[rec_id] = mix
	_config_dicts[rec_id] = mix.to_dictionary()


func _spec_files_valid(spec: Dictionary) -> bool:
	return not _validated_spec_entries(spec).is_empty()


func validate_registry() -> String:
	var seen_ids: Dictionary = {}
	var seen_names: Dictionary = {}
	var seen_stems: Dictionary = {}
	var seen_files: Dictionary = {}
	for record in _records:
		var rec_id_raw: Variant = record["id"] if record.has("id") else null
		if not (rec_id_raw is int) or int(rec_id_raw) < 0:
			return "SfxCatalog registry record has invalid id"
		var rec_id: int = int(rec_id_raw)
		if seen_ids.has(rec_id):
			return "SfxCatalog registry duplicate id %d" % rec_id
		seen_ids[rec_id] = true
		var rec_name: String = str(record["name"]) if record.has("name") else ""
		var rec_stem: String = str(record["stem"]) if record.has("stem") else ""
		if rec_name.is_empty() or seen_names.has(rec_name):
			return "SfxCatalog registry empty or duplicate name '%s'" % rec_name
		seen_names[rec_name] = true
		if rec_stem.is_empty() or seen_stems.has(rec_stem):
			return "SfxCatalog registry empty or duplicate stem '%s'" % rec_stem
		seen_stems[rec_stem] = true
		for field in ["volume_db_min", "volume_db_max", "pitch_min", "pitch_max", "max_polyphony"]:
			if not record.has(field):
				return "SfxCatalog registry record %d missing mix field '%s'" % [rec_id, field]
		if not _spec_files_valid(record):
			return "SfxCatalog registry record %d has invalid file list" % rec_id
		var entries: Array = record["files"] if record.has("files") else record["stream_paths"]
		for entry in entries:
			var text: String = str(entry)
			# Stem-variant names (stem_01.wav) belong to one spec; exact duplicate
			# file entries across specs are rejected.
			if seen_files.has(text):
				return "SfxCatalog registry duplicate file '%s'" % text
			seen_files[text] = true
	for alias_name in ALIASES:
		if not seen_ids.has(int(ALIASES[alias_name])):
			return "SfxCatalog alias '%s' targets missing ordinal" % String(alias_name)
	return ""


func register_spec(spec: Dictionary) -> bool:
	if _is_shared_default:
		return false
	if not spec.has("id") or not (spec["id"] is int):
		return false
	var rec_id: int = int(spec["id"])
	if rec_id < 0 or _by_id.has(rec_id):
		return false
	var rec_name: String = str(spec["name"]) if spec.has("name") else ""
	var rec_stem: String = str(spec["stem"]) if spec.has("stem") else ""
	if rec_name.is_empty() or _by_name.has(rec_name):
		return false
	if rec_stem.is_empty() or _by_stem.has(rec_stem):
		return false
	for field in ["volume_db_min", "volume_db_max", "pitch_min", "pitch_max", "max_polyphony"]:
		if not spec.has(field):
			return false
	if not _spec_files_valid(spec):
		return false
	for entry in _raw_spec_entries(spec):
		for existing in _records:
			var existing_entries: Array = existing["files"] if existing.has("files") else existing["stream_paths"]
			if existing_entries.has(entry):
				return false
	_append_record(spec.duplicate(true))
	return true


func ordinal_for_name(event_name: String) -> int:
	if ALIASES.has(event_name) and _by_id.has(int(ALIASES[event_name])):
		return int(ALIASES[event_name])
	if _by_name.has(event_name):
		return int(_by_name[event_name])
	return -1


func name_for_ordinal(event_ordinal: int) -> String:
	if _by_id.has(event_ordinal):
		return str((_by_id[event_ordinal] as Dictionary)["name"])
	return ""


func stem_for_ordinal(event_ordinal: int) -> String:
	if _by_id.has(event_ordinal):
		return str((_by_id[event_ordinal] as Dictionary)["stem"])
	return ""


func config_for_ordinal(event_ordinal: int) -> Dictionary:
	if not _config_dicts.has(event_ordinal):
		return {}
	return _config_dicts[event_ordinal] as Dictionary


func mix_config_for_ordinal(event_ordinal: int) -> SfxMixConfig:
	if not _mix_configs.has(event_ordinal):
		return null
	return _mix_configs[event_ordinal] as SfxMixConfig


func spec_for_ordinal(event_ordinal: int) -> Dictionary:
	if not _by_id.has(event_ordinal):
		return {}
	return (_by_id[event_ordinal] as Dictionary).duplicate(true)


func stream_paths_for_ordinal(event_ordinal: int, sfx_dir: String = "res://assets/sounds/") -> PackedStringArray:
	if not _by_id.has(event_ordinal):
		return PackedStringArray()
	return stream_paths_for_spec(_by_id[event_ordinal] as Dictionary, sfx_dir)


func event_names() -> Array[String]:
	var out: Array[String] = []
	for rec_id in _ids_in_order:
		out.append(str((_by_id[rec_id] as Dictionary)["name"]))
	return out


func event_stems() -> Array[String]:
	var out: Array[String] = []
	for rec_id in _ids_in_order:
		out.append(str((_by_id[rec_id] as Dictionary)["stem"]))
	return out


func event_stems_by_ordinal() -> Dictionary:
	var out: Dictionary = {}
	for rec_id in _ids_in_order:
		out[rec_id] = str((_by_id[rec_id] as Dictionary)["stem"])
	return out


func files_for_ordinal(event_ordinal: int) -> PackedStringArray:
	var out := PackedStringArray()
	if not _by_id.has(event_ordinal):
		return out
	var record: Dictionary = _by_id[event_ordinal]
	var entries: Array = record["files"] if record.has("files") else record["stream_paths"]
	var names: Array[String] = []
	for entry in entries:
		names.append(str(entry))
	names.sort()
	out.append_array(names)
	return out


func all_files() -> Array[String]:
	var out: Array[String] = []
	for rec_id in _ids_in_order:
		out.append_array(files_for_ordinal(rec_id))
	return out


func event_ids() -> Array[int]:
	var out: Array[int] = _ids_in_order.duplicate()
	out.sort()
	return out


func is_registered(event_ordinal: int) -> bool:
	return _by_id.has(event_ordinal)
