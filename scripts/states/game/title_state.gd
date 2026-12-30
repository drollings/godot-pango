extends State

func enter() -> void:
	var gm = GameConfig.gm()
	if gm != null:
		gm.set("is_paused", false)
	GameConfig.play_music("title", 0.45)
