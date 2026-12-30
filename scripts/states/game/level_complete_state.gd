extends State

func enter() -> void:
	var sm = GameConfig.sound()
	if sm != null:
		sm.call("stop_slide")
	GameConfig.play_sfx_named("ROUND_CLEAR")
	GameConfig.play_music("title", 0.6)
