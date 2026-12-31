class_name SfxCatalog
extends RefCounted

## Single source of truth for sound identity and mix configuration: one spec row
## per Event ordinal carrying canonical name, file stem, and playback mix values.
## NAMES/STEMS/EVENT_CONFIG are derived compatibility accessors.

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
	{"name": "STEP", "stem": "step", "volume_db_min": -8.0, "volume_db_max": -6.0, "pitch_min": 0.92, "pitch_max": 1.08, "max_polyphony": 2},
	{"name": "PUSH", "stem": "push", "volume_db_min": -1.0, "volume_db_max": 1.0, "pitch_min": 0.94, "pitch_max": 1.06, "max_polyphony": 5},
	{"name": "SHATTER", "stem": "shatter", "volume_db_min": -1.0, "volume_db_max": 1.0, "pitch_min": 0.92, "pitch_max": 1.12, "max_polyphony": 6},
	{"name": "SQUISH", "stem": "squish", "volume_db_min": -1.0, "volume_db_max": 0.5, "pitch_min": 0.95, "pitch_max": 1.08, "max_polyphony": 6},
	{"name": "PLAYER_HIT", "stem": "player_hit", "volume_db_min": 0.0, "volume_db_max": 1.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2},
	{"name": "ROUND_CLEAR", "stem": "round_clear", "volume_db_min": -1.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2},
	{"name": "DIAMOND", "stem": "diamond", "volume_db_min": -1.0, "volume_db_max": 0.0, "pitch_min": 0.98, "pitch_max": 1.04, "max_polyphony": 3},
	{"name": "HATCH", "stem": "hatch", "volume_db_min": -4.0, "volume_db_max": -2.0, "pitch_min": 0.95, "pitch_max": 1.08, "max_polyphony": 3},
	{"name": "STUN", "stem": "stun", "volume_db_min": -3.0, "volume_db_max": -1.0, "pitch_min": 0.92, "pitch_max": 1.1, "max_polyphony": 3},
	{"name": "BUMP", "stem": "bump", "volume_db_min": -6.0, "volume_db_max": -3.0, "pitch_min": 0.85, "pitch_max": 1.1, "max_polyphony": 3},
	{"name": "CRACK", "stem": "crack", "volume_db_min": -2.0, "volume_db_max": 0.0, "pitch_min": 0.95, "pitch_max": 1.1, "max_polyphony": 5},
	{"name": "CLINK", "stem": "clink", "volume_db_min": -4.0, "volume_db_max": -2.0, "pitch_min": 0.94, "pitch_max": 1.08, "max_polyphony": 4},
	{"name": "UI_SELECT", "stem": "ui_select", "volume_db_min": -2.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 3},
	{"name": "TALLY", "stem": "tally", "volume_db_min": -5.0, "volume_db_max": -3.0, "pitch_min": 0.95, "pitch_max": 1.1, "max_polyphony": 3},
	{"name": "EXTRA_LIFE", "stem": "extra_life", "volume_db_min": -1.0, "volume_db_max": 0.0, "pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2},
	{"name": "KICK", "stem": "kick", "volume_db_min": 0.0, "volume_db_max": 1.5, "pitch_min": 0.95, "pitch_max": 1.05, "max_polyphony": 5},
	{"name": "RUSTLE", "stem": "rustle", "volume_db_min": -13.0, "volume_db_max": -10.0, "pitch_min": 0.9, "pitch_max": 1.1, "max_polyphony": 3},
]

## Legacy/alternate names resolved onto canonical ordinals.
const ALIASES: Dictionary = {
	"PECK": Event.KICK,  ## Peck reuses the crisp kick stream.
}

static var NAMES: Array[String] = []
static var STEMS: Array[String] = []
static var EVENT_CONFIG: Dictionary = {}

static func _static_init() -> void:
	for i in range(SPECS.size()):
		var row: Dictionary = SPECS[i]
		NAMES.append(String(row["name"]))
		STEMS.append(String(row["stem"]))
		EVENT_CONFIG[i] = {
			"volume_db_min": float(row["volume_db_min"]),
			"volume_db_max": float(row["volume_db_max"]),
			"pitch_min": float(row["pitch_min"]),
			"pitch_max": float(row["pitch_max"]),
			"max_polyphony": int(row["max_polyphony"]),
		}

static func validate() -> String:
	var enum_keys := Event.keys()
	if SPECS.size() != enum_keys.size():
		return "SfxCatalog spec count %d does not match Event count %d" % [SPECS.size(), enum_keys.size()]
	if NAMES.size() != SPECS.size() or STEMS.size() != SPECS.size():
		return "SfxCatalog derived accessors out of sync with specs"
	var seen_stems: Dictionary = {}
	for i in range(SPECS.size()):
		var row: Dictionary = SPECS[i]
		var expected_name := String(enum_keys[i])
		var name := String(row["name"])
		var stem := String(row["stem"])
		if name != expected_name:
			return "SfxCatalog row %d name '%s' != enum key '%s'" % [i, name, expected_name]
		if NAMES[i] != name or STEMS[i] != stem:
			return "SfxCatalog compatibility arrays out of sync at row %d" % i
		if stem == "" or seen_stems.has(stem):
			return "SfxCatalog row %d has empty or duplicate stem '%s'" % [i, stem]
		seen_stems[stem] = true
		var cfg := config_for_event(i)
		for field in ["volume_db_min", "volume_db_max", "pitch_min", "pitch_max", "max_polyphony"]:
			if not cfg.has(field):
				return "SfxCatalog row %d missing mix field '%s'" % [i, field]
	for alias_name in ALIASES:
		var target := int(ALIASES[alias_name])
		if target < 0 or target >= SPECS.size():
			return "SfxCatalog alias '%s' targets invalid ordinal %d" % [String(alias_name), target]
	return ""

static func ordinal_of(event_name: String) -> int:
	if ALIASES.has(event_name):
		return int(ALIASES[event_name])
	var idx := NAMES.find(event_name)
	return idx if idx >= 0 else 0

static func name_for_event(event_ordinal: int) -> String:
	if event_ordinal >= 0 and event_ordinal < NAMES.size():
		return NAMES[event_ordinal]
	return ""

static func stem_for_event(event_ordinal: int) -> String:
	if event_ordinal >= 0 and event_ordinal < STEMS.size():
		return STEMS[event_ordinal]
	return ""

static func config_for_event(event_ordinal: int) -> Dictionary:
	if not EVENT_CONFIG.has(event_ordinal):
		return {}
	return EVENT_CONFIG[event_ordinal] as Dictionary

static func stems_by_ordinal() -> Dictionary:
	var out: Dictionary = {}
	for i in range(STEMS.size()):
		out[i] = STEMS[i]
	return out
