class_name SoundManagerAudioPort
extends AudioPort

## Concrete audio port over the typed SoundManager script. Volume applies
## read the optional typed GameManager fields directly (no cycle: the
## manager script never references this concrete adapter).

const SoundScript = preload("res://scripts/sound_manager.gd")
const ManagerScript = preload("res://scripts/game_manager.gd")

var sound: SoundScript = null
var manager: ManagerScript = null


func _init(p_sound: SoundScript = null, p_manager: ManagerScript = null) -> void:
	sound = p_sound
	manager = p_manager


func play_sfx(event_id: int, volume_db_override: float = NAN, pitch_override: float = NAN, extra_volume_db: float = 0.0) -> void:
	if sound != null:
		sound.play_sfx_config(event_id, volume_db_override, pitch_override, extra_volume_db)


func play_sfx_overrides(event_id: int, overrides: Dictionary) -> void:
	if sound != null:
		sound.play_sfx(event_id, overrides)


func play_music(track: String, fade: float = GameTuning.DEFAULT_MUSIC_FADE) -> void:
	if sound != null:
		sound.play_music(track, fade)


func set_slide_active(active: bool, intensity: float = 0.5) -> void:
	if sound != null:
		sound.set_slide_active(active, intensity)


func stop_slide() -> void:
	if sound != null:
		sound.stop_slide()


func pause_music(fade_duration: float = 0.15) -> void:
	if sound != null:
		sound.pause_music(fade_duration)


func resume_music(fade_duration: float = 0.2) -> void:
	if sound != null:
		sound.resume_music(fade_duration)


func stop_music() -> void:
	if sound != null:
		sound.stop_music()


func current_track() -> String:
	return sound.current_track() if sound != null else ""


func has_active_music_player() -> bool:
	return sound.active_music_player() != null if sound != null else false


func apply_sfx_volume(linear: float) -> void:
	if sound != null:
		sound.apply_sfx_volume(linear)


func apply_music_volume(linear: float) -> void:
	if sound != null:
		sound.apply_music_volume(linear)


func apply_volumes_from_settings() -> void:
	if sound == null:
		return
	if manager != null:
		sound.apply_sfx_volume(manager.sound_fx_volume)
		sound.apply_music_volume(manager.music_volume)
	else:
		sound.apply_volumes_from_settings()
