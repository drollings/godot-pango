extends State

func enter() -> void:
	var gm = GameConfig.gm()
	if gm != null:
		gm.set("is_paused", false)
	var sm = GameConfig.sound()
	if sm != null:
		if String(sm.get("_current_music_path")).ends_with("gameplay.wav") and sm.get("_music_active_player") != null:
			sm.call("resume_music", 0.2)
		else:
			GameConfig.play_music("gameplay", 0.3)
		sm.call("resume_all")
