extends State


func enter() -> void:
	var a := audio_port()
	if a == null:
		return
	a.stop_slide()
	a.play_sfx(SfxCatalog.Event.ROUND_CLEAR)
	a.play_music("title", 0.6)
