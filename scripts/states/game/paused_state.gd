extends State


func enter() -> void:
	var a := audio_port()
	if a == null:
		return
	a.stop_slide()
	a.pause_music(0.12)
	a.play_sfx(SfxCatalog.Event.UI_SELECT, NAN, 0.85)
