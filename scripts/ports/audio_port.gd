class_name AudioPort
extends RefCounted

## Typed audio role port. Canonical playback takes typed overrides; the
## dictionary override form converts through decode_overrides exactly once.


class OverrideValues:
	var volume_db: float = NAN
	var pitch: float = NAN
	var extra_volume_db: float = 0.0


static func decode_overrides(overrides: Dictionary) -> OverrideValues:
	var out := OverrideValues.new()
	out.volume_db = float(overrides["volume_db"]) if overrides.has("volume_db") else NAN
	out.pitch = float(overrides["pitch"]) if overrides.has("pitch") else NAN
	var pan: float = float(overrides["pan"]) if overrides.has("pan") else 0.0
	out.extra_volume_db = absf(pan) * -2.0 if pan != 0.0 else 0.0
	return out


func play_sfx(_event: int, _volume_db_override: float = NAN, _pitch_override: float = NAN, _extra_volume_db: float = 0.0) -> void:
	pass


func play_sfx_overrides(event: int, overrides: Dictionary) -> void:
	var values: OverrideValues = decode_overrides(overrides)
	play_sfx(event, values.volume_db, values.pitch, values.extra_volume_db)


func play_music(_track: String, _fade: float = GameTuning.DEFAULT_MUSIC_FADE) -> void:
	pass


func set_slide_active(_active: bool, _intensity: float = 0.5) -> void:
	pass


func stop_slide() -> void:
	pass


func pause_music(_fade_duration: float = 0.15) -> void:
	pass


func resume_music(_fade_duration: float = 0.2) -> void:
	pass


func stop_music() -> void:
	pass


func current_track() -> String:
	return ""


func has_active_music_player() -> bool:
	return false


func apply_sfx_volume(_linear: float) -> void:
	pass


func apply_music_volume(_linear: float) -> void:
	pass


func apply_volumes_from_settings() -> void:
	pass
