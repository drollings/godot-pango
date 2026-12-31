extends State


func enter() -> void:
	var a := audio_port()
	if a != null:
		a.play_music("title", 0.45)
