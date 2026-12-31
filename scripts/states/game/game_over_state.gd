extends State

func enter() -> void:
	var svc := get_services()
	svc.stop_slide()
	svc.pause_music(0.25)
	svc.play_sfx_named("PLAYER_HIT", {"pitch": 0.75})
