class_name OverlayHandle
extends RefCounted

## Typed handle over an overlay shell root + card panel.

var root: Control = null
var card: Panel = null


func _init(p_root: Control = null, p_card: Panel = null) -> void:
	root = p_root
	card = p_card
