## sound_manager.gd
## Autoload singleton: SoundManager (mirrors reference project's SoundManager)
##
## Audio bus layout (`default_bus_layout.tres`, plus auto-heal if missing):
##   Master
##   ├── Music   (title & gameplay chiptune loops)
##   └── SFX     (pooled one-shot SFX + block slide loop)
##
## Variant file discovery:
##   shatter.wav or shatter_01.wav, shatter_02.wav ... map to one SoundEvent.

extends Node

enum SoundEvent {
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

const SFX_DIR := "res://assets/sounds/"
const MUSIC_DIR := "res://assets/music/"
const SFX_FALLBACK_PLAYERS := 16  ## One-shot SFX player pool size (AudioStreamPlayer per voice).

## File stems per SoundEvent ordinal, from the shared SfxCatalog.
var EVENT_STEMS: Dictionary = SfxCatalog.stems_by_ordinal()

const EVENT_CONFIG: Dictionary = {
	SoundEvent.STEP: {
		"volume_db_min": -8.0, "volume_db_max": -6.0,
		"pitch_min": 0.92, "pitch_max": 1.08, "max_polyphony": 2,
	},
	SoundEvent.PUSH: {
		"volume_db_min": -1.0, "volume_db_max": 1.0,
		"pitch_min": 0.94, "pitch_max": 1.06, "max_polyphony": 5,
	},
	SoundEvent.SHATTER: {
		"volume_db_min": -1.0, "volume_db_max": 1.0,
		"pitch_min": 0.92, "pitch_max": 1.12, "max_polyphony": 6,
	},
	SoundEvent.SQUISH: {
		"volume_db_min": -1.0, "volume_db_max": 0.5,
		"pitch_min": 0.95, "pitch_max": 1.08, "max_polyphony": 6,
	},
	SoundEvent.PLAYER_HIT: {
		"volume_db_min": 0.0, "volume_db_max": 1.0,
		"pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2,
	},
	SoundEvent.ROUND_CLEAR: {
		"volume_db_min": -1.0, "volume_db_max": 0.0,
		"pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2,
	},
	SoundEvent.DIAMOND: {
		"volume_db_min": -1.0, "volume_db_max": 0.0,
		"pitch_min": 0.98, "pitch_max": 1.04, "max_polyphony": 3,
	},
	SoundEvent.HATCH: {
		"volume_db_min": -4.0, "volume_db_max": -2.0,
		"pitch_min": 0.95, "pitch_max": 1.08, "max_polyphony": 3,
	},
	SoundEvent.STUN: {
		"volume_db_min": -3.0, "volume_db_max": -1.0,
		"pitch_min": 0.92, "pitch_max": 1.1, "max_polyphony": 3,
	},
	SoundEvent.BUMP: {
		"volume_db_min": -6.0, "volume_db_max": -3.0,
		"pitch_min": 0.85, "pitch_max": 1.1, "max_polyphony": 3,
	},
	SoundEvent.CRACK: {
		"volume_db_min": -2.0, "volume_db_max": 0.0,
		"pitch_min": 0.95, "pitch_max": 1.1, "max_polyphony": 5,
	},
	SoundEvent.CLINK: {
		"volume_db_min": -4.0, "volume_db_max": -2.0,
		"pitch_min": 0.94, "pitch_max": 1.08, "max_polyphony": 4,
	},
	SoundEvent.UI_SELECT: {
		"volume_db_min": -2.0, "volume_db_max": 0.0,
		"pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 3,
	},
	SoundEvent.TALLY: {
		"volume_db_min": -5.0, "volume_db_max": -3.0,
		"pitch_min": 0.95, "pitch_max": 1.1, "max_polyphony": 3,
	},
	SoundEvent.EXTRA_LIFE: {
		"volume_db_min": -1.0, "volume_db_max": 0.0,
		"pitch_min": 1.0, "pitch_max": 1.0, "max_polyphony": 2,
	},
	SoundEvent.KICK: {
		"volume_db_min": 0.0, "volume_db_max": 1.5,
		"pitch_min": 0.95, "pitch_max": 1.05, "max_polyphony": 5,
	},
	SoundEvent.RUSTLE: {
		"volume_db_min": -13.0, "volume_db_max": -10.0,
		"pitch_min": 0.9, "pitch_max": 1.1, "max_polyphony": 3,
	},
}

const SLIDE_VOLUME_IDLE := -11.0
const SLIDE_VOLUME_FULL := -3.0

var _streams: Dictionary = {}
var _fallback_players: Array[AudioStreamPlayer] = []
var _fallback_idx: int = 0
var _recent_events: Dictionary = {}  ## event -> Array of int msec for polyphony throttle

var _slide_player: AudioStreamPlayer
var _slide_active: bool = false
var _slide_intensity: float = 0.0

var _music_player_a: AudioStreamPlayer
var _music_player_b: AudioStreamPlayer
var _music_active_player: AudioStreamPlayer
var _music_fade_tween: Tween
var _music_pause_tween: Tween
var _current_music_path: String = ""

var _paused: bool = false
var _silent_driver: bool = false
var _initialized: bool = false
var _pending_music_path: String = ""
var _pending_music_fade: float = 0.25

func _ready() -> void:
	_silent_driver = DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy"
	_ensure_buses()
	_build_sfx_player()
	_build_slide_player()
	_build_music_players()
	_load_all_streams()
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
	for i in range(SFX_FALLBACK_PLAYERS):
		var p := AudioStreamPlayer.new()
		p.name = "SFXOneShot_%d" % i
		p.bus = &"SFX"
		add_child(p)
		_fallback_players.append(p)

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

func _load_all_streams() -> void:
	var dir := DirAccess.open(SFX_DIR)
	if dir == null:
		push_warning("SoundManager: SFX directory not found: %s" % SFX_DIR)
		return
	var all_files: Array[String] = []
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir():
			var lower := fname.to_lower()
			if lower.ends_with(".wav") or lower.ends_with(".ogg"):
				all_files.append(fname)
		fname = dir.get_next()
	dir.list_dir_end()
	all_files.sort()

	# Loud guard: catalog NAMES order must match the SoundEvent enum ordinals.
	var enum_map: Dictionary = (get_script() as Script).get_script_constant_map().get("SoundEvent", {})
	for oi in range(SfxCatalog.NAMES.size()):
		var ename: String = SfxCatalog.NAMES[oi]
		if int(enum_map.get(ename, -999)) != oi:
			push_error("SoundManager: SfxCatalog ordinal mismatch for %s (catalog=%d, enum=%s)" % [ename, oi, str(enum_map.get(ename, "missing"))])

	for event: int in EVENT_STEMS:
		var stem: String = EVENT_STEMS[event]
		var matched: Array[AudioStream] = []
		for f in all_files:
			var base := f.get_basename().to_lower()
			if base == stem or (base.begins_with(stem + "_") and base.substr(stem.length() + 1).is_valid_int()):
				var fpath := SFX_DIR + f
				if not ResourceLoader.exists(fpath):
					continue
				var res := ResourceLoader.load(fpath) as AudioStream
				if res:
					matched.append(res)
		if not matched.is_empty():
			_streams[event] = matched

	_slide_streams.clear()
	var slide_path := SFX_DIR + "slide.wav"
	if ResourceLoader.exists(slide_path):
		var s := ResourceLoader.load(slide_path) as AudioStream
		if s != null:
			_configure_loop_stream(s)
			_slide_streams.append(s)
			_slide_player.stream = s

func _process(delta: float) -> void:
	_update_slide_loop(delta)

func _update_slide_loop(delta: float) -> void:
	if _silent_driver or _paused or not _slide_active:
		if _slide_player.playing and (not _slide_active or _paused):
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

func play_sfx(event: SoundEvent, overrides: Dictionary = {}) -> void:
	if _paused or _silent_driver:
		return
	if not _streams.has(event):
		return
	var cfg: Dictionary = EVENT_CONFIG.get(event, {})
	# Enforce max_polyphony per event within a short time window so chain shatters
	# stay punchy without clipping the mix.
	var now_ms := Time.get_ticks_msec()
	var max_p := int(cfg.get("max_polyphony", 4))
	var hist: Array = _recent_events.get(event, [])
	for hi in range(hist.size() - 1, -1, -1):
		if now_ms - int(hist[hi]) >= 160:
			hist.remove_at(hi)
	if hist.size() >= max_p:
		_recent_events[event] = hist
		return
	hist.append(now_ms)
	_recent_events[event] = hist

	var variants: Array = _streams[event]
	var stream: AudioStream = variants[randi() % variants.size()]
	var vol_db: float = float(overrides.get("volume_db", randf_range(cfg.get("volume_db_min", 0.0), cfg.get("volume_db_max", 0.0))))
	var pitch: float = float(overrides.get("pitch", randf_range(cfg.get("pitch_min", 1.0), cfg.get("pitch_max", 1.0))))
	var pan: float = float(overrides.get("pan", 0.0))

	var p := _fallback_players[_fallback_idx]
	_fallback_idx = (_fallback_idx + 1) % _fallback_players.size()
	p.stream = stream
	p.volume_db = vol_db + (absf(pan) * -2.0 if pan != 0.0 else 0.0)
	p.pitch_scale = pitch
	p.play()

func play_music(path: String, fade_duration: float = 0.35) -> void:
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
	if _music_fade_tween and _music_fade_tween.is_valid():
		_music_fade_tween.kill()
	if _music_pause_tween and _music_pause_tween.is_valid():
		_music_pause_tween.kill()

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
	_music_fade_tween.chain().tween_callback(func():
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

func _music_target_db() -> float:
	var mv := 0.4
	var gm = GameConfig.gm()
	if gm != null:
		mv = float(gm.get("music_volume"))
	if mv <= 0.001:
		return -80.0
	return linear_to_db(clampf(mv, 0.001, 1.0))

func pause_music(fade_duration: float = 0.15) -> void:
	if _silent_driver or not _music_active_player.playing:
		return
	if _music_fade_tween and _music_fade_tween.is_valid():
		_music_fade_tween.kill()
	if _music_pause_tween and _music_pause_tween.is_valid():
		_music_pause_tween.kill()
	var p := _music_active_player
	_music_pause_tween = create_tween()
	_music_pause_tween.tween_property(p, "volume_db", -40.0, fade_duration)
	_music_pause_tween.tween_callback(func(): if is_instance_valid(p): p.stream_paused = true)

func resume_music(fade_duration: float = 0.2) -> void:
	if _silent_driver:
		return
	var p := _music_active_player
	if p.stream == null:
		return
	if not p.playing:
		p.play()
	p.stream_paused = false
	if _music_fade_tween and _music_fade_tween.is_valid():
		_music_fade_tween.kill()
	if _music_pause_tween and _music_pause_tween.is_valid():
		_music_pause_tween.kill()
	var t := create_tween()
	t.tween_property(p, "volume_db", _music_target_db(), fade_duration)

func stop_music() -> void:
	if _music_pause_tween and _music_pause_tween.is_valid():
		_music_pause_tween.kill()
	_music_player_a.stop()
	_music_player_b.stop()
	_current_music_path = ""

func _fade_out_player(player: AudioStreamPlayer, duration: float) -> void:
	if duration <= 0.0:
		player.stop()
		return
	var t := create_tween()
	t.tween_property(player, "volume_db", -80.0, duration)
	t.tween_callback(player.stop)

func resume_all() -> void:
	_paused = false

func set_sfx_volume(linear: float) -> void:
	_set_bus_volume(&"SFX", linear)
	var gm = GameConfig.gm()
	if gm != null:
		gm.set("sound_fx_volume", linear)

func set_music_volume(linear: float) -> void:
	_set_bus_volume(&"Music", 1.0)  # Per-player music dB handles music volume scaling cleanly.
	var gm = GameConfig.gm()
	if gm != null:
		gm.set("music_volume", linear)
		if _music_active_player.playing:
			_music_active_player.volume_db = _music_target_db()

func apply_volumes_from_settings() -> void:
	var gm = GameConfig.gm()
	if gm != null:
		_set_bus_volume(&"SFX", float(gm.get("sound_fx_volume")))
		_set_bus_volume(&"Music", 1.0)
	else:
		_set_bus_volume(&"SFX", GameConfig.DEFAULT_SFX_VOLUME)
		_set_bus_volume(&"Music", 1.0)

## Stop every playback and release stream references on exit. Without this,
## abrupt process ends (editor Stop / SIGTERM) leak the AudioServer-side
## polyphonic/WAV playback objects and the music stream resources, which the
## engine reports as ObjectDB/resource leaks at exit. Clean quits already
## tore the tree down in order, so this is a no-op for them.
func _exit_tree() -> void:
	if _music_fade_tween != null and _music_fade_tween.is_valid():
		_music_fade_tween.kill()
	if _music_pause_tween != null and _music_pause_tween.is_valid():
		_music_pause_tween.kill()
	for p in _fallback_players:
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
	AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(linear, 0.001, 2.0)))
