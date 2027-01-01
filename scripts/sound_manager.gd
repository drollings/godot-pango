## sound_manager.gd
## Autoload singleton: SoundManager (mirrors reference project's SoundManager)
##
## Audio bus layout (`default_bus_layout.tres`, plus auto-heal if missing):
##   Master
##   ├── Music   (title & gameplay chiptune loops)
##   └── SFX     (pooled one-shot SFX + block slide loop)
##
## Stream paths come from the SfxCatalog spec rows (single owner of validation).

extends Node

const SFX_DIR := "res://assets/sounds/"
const MUSIC_DIR := "res://assets/music/"
const SLIDE_FILE := "slide.wav"
const SFX_ONE_SHOT_PLAYERS := 16  ## One-shot SFX player pool size (AudioStreamPlayer per voice).
const AUDIO_RNG_SEED := 0x50414E47  ## Private deterministic jitter stream (never gameplay RNG).

var catalog: SfxCatalog = SfxCatalog.shared()

const SLIDE_VOLUME_IDLE := -11.0
const SLIDE_VOLUME_FULL := -3.0

var _streams: Dictionary = {}
var _one_shot_players: Array[AudioStreamPlayer] = []
var _one_shot_index: int = 0
var _recent_events: Dictionary = {}  ## event -> Array of int msec for polyphony throttle
var _warned_unknown_events: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _sfx_volume: float = GameTuning.DEFAULT_SFX_VOLUME
var _music_volume: float = GameTuning.DEFAULT_MUSIC_VOLUME

var _slide_player: AudioStreamPlayer
var _slide_active: bool = false
var _slide_intensity: float = 0.0

var _music_player_a: AudioStreamPlayer
var _music_player_b: AudioStreamPlayer
var _music_active_player: AudioStreamPlayer
var _music_fade_tween: Tween
var _music_pause_tween: Tween
var _current_music_path: String = ""

var _silent_driver: bool = false
var _initialized: bool = false
var _pending_music_path: String = ""
var _pending_music_fade: float = 0.25


func _ready() -> void:
	_rng.seed = AUDIO_RNG_SEED
	_silent_driver = (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	_ensure_buses()
	_build_sfx_player()
	_build_slide_player()
	_build_music_players()
	load_streams(catalog)
	apply_volumes_from_settings()
	_initialized = true
	if _pending_music_path != "":
		var pend_path := _pending_music_path
		var pend_fade := _pending_music_fade
		_pending_music_path = ""
		play_music(pend_path, pend_fade)


func _ensure_buses() -> void:
	if AudioServer.get_bus_index(&"SFX") == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, &"SFX")
		AudioServer.set_bus_send(AudioServer.get_bus_index(&"SFX"), &"Master")
	if AudioServer.get_bus_index(&"Music") == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, &"Music")
		AudioServer.set_bus_send(AudioServer.get_bus_index(&"Music"), &"Master")


func _build_sfx_player() -> void:
	# SFX voices use a pool of one-shot AudioStreamPlayers. (An always-running
	# AudioStreamPolyphonic player was retired: its server-side playback object
	# leaked at abrupt exits even when stopped in _exit_tree.)
	for i in range(SFX_ONE_SHOT_PLAYERS):
		var p := AudioStreamPlayer.new()
		p.name = "SFXOneShot_%d" % i
		p.bus = &"SFX"
		add_child(p)
		_one_shot_players.append(p)


func _build_slide_player() -> void:
	_slide_player = AudioStreamPlayer.new()
	_slide_player.name = "SlideLoopPlayer"
	_slide_player.bus = &"SFX"
	_slide_player.volume_db = SLIDE_VOLUME_IDLE
	add_child(_slide_player)


func _build_music_players() -> void:
	_music_player_a = _make_music_player("MusicA")
	_music_player_b = _make_music_player("MusicB")
	_music_active_player = _music_player_a


func _make_music_player(p_name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = p_name
	player.bus = &"Music"
	player.volume_db = -80.0
	add_child(player)
	return player


func has_stream_for_event(event_id: int) -> bool:
	return _streams.has(event_id)


func stream_for_event(event_id: int, variant_index: int = 0) -> AudioStream:
	if not _streams.has(event_id):
		return null
	var variants: Array = _streams[event_id]
	if variant_index < 0 or variant_index >= variants.size():
		return null
	return variants[variant_index] as AudioStream


func stream_variants_for_event(event_id: int) -> Array:
	if not _streams.has(event_id):
		return []
	return (_streams[event_id] as Array).duplicate()


func load_streams(active_catalog: SfxCatalog = null) -> void:
	var use_catalog: SfxCatalog = active_catalog if active_catalog != null else catalog
	_streams.clear()
	_recent_events.clear()
	_warned_unknown_events.clear()
	_load_event_streams(use_catalog)
	_slide_streams.clear()
	_load_slide_stream()


func _load_slide_stream() -> void:
	var slide_path := SFX_DIR + SLIDE_FILE
	if ResourceLoader.exists(slide_path):
		var s := ResourceLoader.load(slide_path) as AudioStream
		if s != null:
			_configure_loop_stream(s)
			_slide_streams.append(s)
			_slide_player.stream = s


func _load_event_streams(active_catalog: SfxCatalog) -> void:
	var catalog_error := active_catalog.validate_registry()
	if catalog_error != "":
		push_error("SoundManager: " + catalog_error)
	for event in active_catalog.event_ids():
		var paths: PackedStringArray = active_catalog.stream_paths_for_ordinal(event)
		var matched: Array[AudioStream] = []
		for fpath in paths:
			if not ResourceLoader.exists(fpath):
				continue
			var res := ResourceLoader.load(fpath) as AudioStream
			if res:
				matched.append(res)
		if not matched.is_empty():
			_streams[event] = matched


func _process(delta: float) -> void:
	_update_slide_loop(delta)


func _update_slide_loop(delta: float) -> void:
	if _silent_driver or not _slide_active:
		if _slide_player.playing:
			_slide_player.stop()
		return
	if _slide_player.stream == null and _slide_streams.size() > 0:
		_slide_player.stream = _slide_streams[0]
		_configure_loop_stream(_slide_player.stream)
	if _slide_player.stream != null and not _slide_player.playing:
		_slide_player.volume_db = SLIDE_VOLUME_IDLE
		_slide_player.play()
	var target_vol := lerpf(SLIDE_VOLUME_IDLE, SLIDE_VOLUME_FULL, clampf(_slide_intensity, 0.0, 1.0))
	_slide_player.volume_db = move_toward(_slide_player.volume_db, target_vol, 45.0 * delta)
	_slide_player.pitch_scale = lerpf(0.85, 1.35, clampf(_slide_intensity, 0.0, 1.0))


var _slide_streams: Array[AudioStream] = []


func _configure_loop_stream(stream: AudioStream) -> void:
	if stream is AudioStreamWAV:
		var w := stream as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true


func set_slide_active(active: bool, intensity: float = 0.5) -> void:
	_slide_active = active and not _silent_driver
	_slide_intensity = clampf(intensity, 0.0, 1.0)
	if not active and _slide_player != null:
		_slide_player.stop()


func stop_slide() -> void:
	set_slide_active(false)


func play_sfx_config(event: int, volume_db_override: float = NAN, pitch_override: float = NAN, extra_volume_db: float = 0.0) -> void:
	if not catalog.is_registered(event):
		_warn_unknown_event_once(event)
		return
	if _silent_driver:
		return
	if not _streams.has(event):
		return
	var mix: SfxMixConfig = catalog.mix_config_for_ordinal(event)
	if mix == null:
		return
	var now_ms := Time.get_ticks_msec()
	var hist: Array = _recent_events.get(event, [])
	for hi in range(hist.size() - 1, -1, -1):
		if now_ms - int(hist[hi]) >= 160:
			hist.remove_at(hi)
	if hist.size() >= mix.max_polyphony:
		_recent_events[event] = hist
		return
	hist.append(now_ms)
	_recent_events[event] = hist
	var variants: Array = _streams[event]
	var stream: AudioStream = variants[_rng.randi() % variants.size()]
	var rolled_vol: float = _rng.randf_range(mix.volume_db_min, mix.volume_db_max)
	var vol_db: float = volume_db_override if not is_nan(volume_db_override) else rolled_vol
	var rolled_pitch: float = _rng.randf_range(mix.pitch_min, mix.pitch_max)
	var pitch: float = pitch_override if not is_nan(pitch_override) else rolled_pitch
	var p := _one_shot_players[_one_shot_index]
	_one_shot_index = (_one_shot_index + 1) % _one_shot_players.size()
	p.stream = stream
	p.volume_db = vol_db + extra_volume_db
	p.pitch_scale = pitch
	p.play()


func _warn_unknown_event_once(event: int) -> void:
	if _warned_unknown_events.has(event):
		return
	_warned_unknown_events[event] = true
	push_warning("SoundManager: unknown SFX event %d ignored" % event)


func play_music(path: String, fade_duration: float = GameTuning.DEFAULT_MUSIC_FADE) -> void:
	if not _initialized:
		_pending_music_path = path
		_pending_music_fade = fade_duration
		return
	if path != "" and not path.ends_with(".wav") and not path.ends_with(".ogg"):
		path += ".wav"
	if path != "" and path.begins_with("res://") == false:
		path = MUSIC_DIR + path
	if _silent_driver:
		_current_music_path = path
		return
	if path == _current_music_path and _music_active_player.playing:
		return
	if path != "" and not ResourceLoader.exists(path):
		# Not yet imported (e.g. first headless editor scan) — fail soft, never hard error.
		_current_music_path = path
		return
	_kill_music_fade_tween()
	_kill_music_pause_tween()

	if path == "":
		_fade_out_player(_music_active_player, fade_duration)
		_current_music_path = ""
		return

	var stream := ResourceLoader.load(path) as AudioStream
	if stream == null:
		push_warning("SoundManager: could not load music '%s'" % path)
		return
	_configure_loop_stream(stream)

	var incoming := _music_player_b if _music_active_player == _music_player_a else _music_player_a
	var outgoing := _music_active_player
	incoming.stream = stream
	incoming.volume_db = -80.0 if fade_duration > 0.01 else _music_target_db()
	incoming.play()

	if fade_duration <= 0.01:
		if outgoing != incoming:
			outgoing.stop()
			outgoing.volume_db = -80.0
		_music_active_player = incoming
		_current_music_path = path
		return

	var target_db := _music_target_db()
	_music_fade_tween = create_tween().set_parallel(true)
	_music_fade_tween.tween_property(incoming, "volume_db", target_db, fade_duration)
	_music_fade_tween.tween_property(outgoing, "volume_db", -80.0, fade_duration)
	_music_fade_tween.chain().tween_callback(
		func():
			if outgoing != incoming and is_instance_valid(outgoing):
				outgoing.stop()
				outgoing.volume_db = -80.0
			_music_active_player = incoming
	)
	_current_music_path = path


## Public read-only view of active music state (avoids callers reading private fields).
func current_track() -> String:
	return _current_music_path


func active_music_player() -> AudioStreamPlayer:
	return _music_active_player


func _kill_music_fade_tween() -> void:
	if _music_fade_tween != null and _music_fade_tween.is_valid():
		_music_fade_tween.kill()
	_music_fade_tween = null


func _kill_music_pause_tween() -> void:
	if _music_pause_tween != null and _music_pause_tween.is_valid():
		_music_pause_tween.kill()
	_music_pause_tween = null


func _music_target_db() -> float:
	if GameTuning.is_muted_linear(_music_volume):
		return -80.0
	return linear_to_db(clampf(_music_volume, 0.001, 1.0))


func pause_music(fade_duration: float = 0.15) -> void:
	if _silent_driver or not _music_active_player.playing:
		return
	_kill_music_fade_tween()
	_kill_music_pause_tween()
	var p := _music_active_player
	_music_pause_tween = create_tween()
	_music_pause_tween.tween_property(p, "volume_db", -40.0, fade_duration)
	_music_pause_tween.tween_callback(
		func() -> void:
			if is_instance_valid(p):
				p.stream_paused = true
	)


func resume_music(fade_duration: float = 0.2) -> void:
	if _silent_driver:
		return
	var p := _music_active_player
	if p.stream == null:
		return
	if not p.playing:
		p.play()
	p.stream_paused = false
	_kill_music_fade_tween()
	_kill_music_pause_tween()
	_music_fade_tween = create_tween()
	_music_fade_tween.tween_property(p, "volume_db", _music_target_db(), fade_duration)


func stop_music() -> void:
	_kill_music_fade_tween()
	_kill_music_pause_tween()
	for player in [_music_player_a, _music_player_b]:
		if player != null:
			player.stop()
			player.volume_db = -80.0
			player.stream_paused = false
	_music_active_player = _music_player_a
	_current_music_path = ""


func _fade_out_player(player: AudioStreamPlayer, duration: float) -> void:
	if player == null:
		return
	if duration <= 0.0:
		player.stop()
		player.volume_db = -80.0
		return
	_kill_music_fade_tween()
	_music_fade_tween = create_tween()
	_music_fade_tween.tween_property(player, "volume_db", -80.0, duration)
	_music_fade_tween.tween_callback(
		func() -> void:
			if is_instance_valid(player):
				player.stop()
				player.volume_db = -80.0
	)


func apply_sfx_volume(linear: float) -> void:
	_sfx_volume = clampf(linear, 0.0, 1.0)
	_set_bus_volume(&"SFX", _sfx_volume)


func apply_music_volume(linear: float) -> void:
	_music_volume = clampf(linear, 0.0, 1.0)
	if _music_active_player != null:
		_music_active_player.volume_db = _music_target_db()


func apply_volumes_from_settings() -> void:
	apply_sfx_volume(_sfx_volume)
	apply_music_volume(_music_volume)


## Stop every playback and release stream references on exit. Without this,
## abrupt process ends (editor Stop / SIGTERM) leak the AudioServer-side
## polyphonic/WAV playback objects and the music stream resources, which the
## engine reports as ObjectDB/resource leaks at exit. Clean quits already
## tore the tree down in order, so this is a no-op for them.
func _exit_tree() -> void:
	_kill_music_fade_tween()
	_kill_music_pause_tween()
	for p in _one_shot_players:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	if _slide_player != null:
		_slide_player.stop()
		_slide_player.stream = null
	if _music_player_a != null:
		_music_player_a.stop()
		_music_player_a.stream = null
	if _music_player_b != null:
		_music_player_b.stop()
		_music_player_b.stream = null
	_streams.clear()
	_slide_streams.clear()


func _set_bus_volume(bus_name: StringName, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	var muted: bool = GameTuning.is_muted_linear(linear)
	AudioServer.set_bus_mute(idx, muted)
	if muted:
		AudioServer.set_bus_volume_db(idx, -80.0)
	else:
		AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(linear, 0.001, 2.0)))
