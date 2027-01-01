class_name SfxMixConfig
extends RefCounted

## Cached, immutable-by-convention mix values for one SFX event ordinal.
## SoundManager reads these typed fields on the hot playback path without
## allocating a Dictionary per shot.

var volume_db_min: float = 0.0
var volume_db_max: float = 0.0
var pitch_min: float = 1.0
var pitch_max: float = 1.0
var max_polyphony: int = 4


func _init(
	p_volume_db_min: float = 0.0,
	p_volume_db_max: float = 0.0,
	p_pitch_min: float = 1.0,
	p_pitch_max: float = 1.0,
	p_max_polyphony: int = 4,
) -> void:
	volume_db_min = p_volume_db_min
	volume_db_max = p_volume_db_max
	pitch_min = p_pitch_min
	pitch_max = p_pitch_max
	max_polyphony = p_max_polyphony


func to_dictionary() -> Dictionary:
	return {
		"volume_db_min": volume_db_min,
		"volume_db_max": volume_db_max,
		"pitch_min": pitch_min,
		"pitch_max": pitch_max,
		"max_polyphony": max_polyphony,
	}
