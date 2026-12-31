extends State

func enter() -> void:
	var svc := get_services()
	svc.stop_slide()
	svc.play_sfx_named("ROUND_CLEAR")
	svc.play_music("title", 0.6)
