class_name OverlayContext
extends RefCounted

## Data handed to an overlay before it enters the tree (round summaries).

var summary: Dictionary = {}


func _init(p_summary: Dictionary = {}) -> void:
	summary = p_summary.duplicate(true)
