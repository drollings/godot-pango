class_name SfxCatalog
extends RefCounted

## Single source of truth for sound identity: event names in SoundEvent
## ordinal order, their file stems, and name aliases. Consumed by
## SoundManager (file stems), GameConfig (name -> ordinal resolution), and
## tools/retro_sfx.py (builder coverage validation). SoundManager validates
## at startup that its SoundEvent enum still matches NAMES order.

const NAMES: Array[String] = [
	"STEP", "PUSH", "SHATTER", "SQUISH", "PLAYER_HIT", "ROUND_CLEAR",
	"DIAMOND", "HATCH", "STUN", "BUMP", "CRACK", "CLINK", "UI_SELECT",
	"TALLY", "EXTRA_LIFE", "KICK", "RUSTLE",
]

const STEMS: Array[String] = [
	"step", "push", "shatter", "squish", "player_hit", "round_clear",
	"diamond", "hatch", "stun", "bump", "crack", "clink", "ui_select",
	"tally", "extra_life", "kick", "rustle",
]

## Legacy/alternate names resolved onto canonical ordinals.
const ALIASES: Dictionary = {
	"PECK": 15,  ## Peck reuses the crisp kick stream.
}

static func ordinal_of(event_name: String) -> int:
	if ALIASES.has(event_name):
		return int(ALIASES[event_name])
	var idx := NAMES.find(event_name)
	return idx if idx >= 0 else 0

static func stem_for_event(event_ordinal: int) -> String:
	if event_ordinal >= 0 and event_ordinal < STEMS.size():
		return STEMS[event_ordinal]
	return ""

static func stems_by_ordinal() -> Dictionary:
	var out: Dictionary = {}
	for i in range(STEMS.size()):
		out[i] = STEMS[i]
	return out
