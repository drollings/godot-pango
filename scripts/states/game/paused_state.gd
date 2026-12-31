extends State

func enter() -> void:
	var svc := get_services()
	svc.stop_slide()
	svc.pause_music(0.12)
	svc.play_sfx_named("UI_SELECT", {"pitch": 0.85})
