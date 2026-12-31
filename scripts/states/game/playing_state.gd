extends State

func enter() -> void:
	var svc := get_services()
	if svc.current_track().ends_with("gameplay.wav") and svc.has_active_music_player():
		svc.resume_music(0.2)
	else:
		svc.play_music("gameplay", 0.3)
