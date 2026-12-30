extends State

func enter() -> void:
	var gm = GameConfig.gm()
	if gm != null:
		gm.set("is_paused", true)
	var sm = GameConfig.sound()
	if sm != null:
		sm.call("stop_slide")
		sm.call("pause_music", 0.12)
	GameConfig.play_sfx_named("UI_SELECT", {"pitch": 0.85})
