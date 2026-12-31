extends State


func enter() -> void:
	var a := audio_port()
	if a == null:
		return
	if a.current_track().ends_with("gameplay.wav") and a.has_active_music_player():
		a.resume_music(0.2)
	else:
		a.play_music("gameplay", 0.3)
