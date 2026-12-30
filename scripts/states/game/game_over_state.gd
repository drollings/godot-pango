extends State

func enter() -> void:
	var sm = GameConfig.sound()
	if sm != null:
		sm.call("stop_slide")
		sm.call("pause_music", 0.25)
	GameConfig.play_sfx_named("PLAYER_HIT", {"pitch": 0.75})
