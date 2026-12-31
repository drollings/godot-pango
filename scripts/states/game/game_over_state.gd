extends State


func enter() -> void:
	var a := audio_port()
	if a == null:
		return
	a.stop_slide()
	a.pause_music(0.25)
	a.play_sfx(SfxCatalog.Event.PLAYER_HIT, NAN, 0.75)
