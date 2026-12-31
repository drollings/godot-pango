class_name UIBarWidget
extends RefCounted

## Typed progress-bar widget (background + fill ColorRects).

var bg: ColorRect = null
var fill: ColorRect = null
var full_width: float = 0.0


func _init(p_bg: ColorRect = null, p_fill: ColorRect = null, p_full_width: float = 0.0) -> void:
	bg = p_bg
	fill = p_fill
	full_width = p_full_width


func set_fraction(fraction: float) -> void:
	if fill != null:
		fill.size.x = full_width * clampf(fraction, 0.0, 1.0)


func to_legacy_dict() -> Dictionary:
	return {"bg": bg, "fill": fill, "full_w": full_width}
