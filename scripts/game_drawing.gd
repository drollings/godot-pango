class_name GameDrawing
extends RefCounted

## Shared vector/text/SVG drawing helpers. SvgManager remains the sole texture
## cache owner; GameDrawing forwards through its registered provider callable.

static var _svg_provider: Callable = Callable()
static var _hud_font: Font = null
static var _unit_circle_cache: Dictionary = {}
## Calibrated native-ellipse activation (policy-driven constants; the
## polygon path remains canonical while USE_NATIVE_ELLIPSE is false).
const USE_NATIVE_ELLIPSE: bool = false
const NATIVE_ELLIPSE_AA_FILL: bool = false
const NATIVE_ELLIPSE_AA_OUTLINE: bool = false


static func set_svg_provider(provider: Callable) -> void:
	_svg_provider = provider


static func get_svg_provider() -> Callable:
	return _svg_provider


static func hud_font() -> Font:
	if _hud_font != null:
		return _hud_font
	if ResourceLoader.exists("res://assets/fonts/SourceCodePro-Bold.otf"):
		_hud_font = ResourceLoader.load("res://assets/fonts/SourceCodePro-Bold.otf") as Font
	if _hud_font == null:
		_hud_font = ThemeDB.fallback_font
	return _hud_font


static func svg_texture(sprite_name: String) -> Texture2D:
	if _svg_provider.is_valid():
		var t: Variant = _svg_provider.call(sprite_name)
		if t is Texture2D:
			return t as Texture2D
	if not _svg_provider.is_valid():
		var ml := Engine.get_main_loop()
		if ml is SceneTree:
			var sm := (ml as SceneTree).root.get_node_or_null("SvgManager")
			if sm != null and sm.has_method("get_sprite"):
				_svg_provider = Callable(sm, "get_sprite")
				var t2: Variant = _svg_provider.call(sprite_name)
				if t2 is Texture2D:
					return t2 as Texture2D
	var path := "res://assets/svg/%s.svg" % sprite_name
	if ResourceLoader.exists(path):
		return ResourceLoader.load(path) as Texture2D
	return null


static func draw_svg_centered(canvas: CanvasItem, sprite_name: String, center: Vector2, size: Vector2, modulate: Color = Color.WHITE) -> void:
	var tex := svg_texture(sprite_name)
	if tex == null:
		return
	var rect := Rect2(center - size * 0.5, size)
	canvas.draw_texture_rect(tex, rect, false, modulate)


static func unit_circle(segments: int = 24) -> PackedVector2Array:
	if _unit_circle_cache.has(segments):
		return _unit_circle_cache[segments] as PackedVector2Array
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a), sin(a)))
	_unit_circle_cache[segments] = pts
	return pts


static func ellipse_points(center: Vector2, radii: Vector2, rot: float = 0.0, segments: int = 24, outline_w: float = 0.0) -> PackedVector2Array:
	var unit := unit_circle(segments)
	var pts := PackedVector2Array()
	pts.resize(segments)
	var rot_x := Vector2(cos(rot), sin(rot))
	var rot_y := Vector2(-sin(rot), cos(rot))
	var rx := radii.x + outline_w * 0.5
	var ry := radii.y + outline_w * 0.5
	for i in range(segments):
		var u: Vector2 = unit[i]
		pts[i] = center + rot_x * (u.x * rx) + rot_y * (u.y * ry)
	return pts


static func draw_ellipse(canvas: CanvasItem, center: Vector2, radii: Vector2, color: Color, outline: Color = Color.TRANSPARENT, outline_w: float = 0.0, rot: float = 0.0, segments: int = 24) -> void:
	if USE_NATIVE_ELLIPSE and rot == 0.0:
		if outline.a > 0.0 and outline_w > 0.0:
			canvas.draw_ellipse(center, radii.x + outline_w * 0.5, radii.y + outline_w * 0.5, outline, true, -1.0, NATIVE_ELLIPSE_AA_OUTLINE)
		canvas.draw_ellipse(center, radii.x, radii.y, color, true, -1.0, NATIVE_ELLIPSE_AA_FILL)
		return
	if outline.a > 0.0 and outline_w > 0.0:
		canvas.draw_colored_polygon(ellipse_points(center, radii, rot, segments, outline_w), outline)
	var pts := ellipse_points(center, radii, rot, segments)
	pts.append(pts[0])
	canvas.draw_colored_polygon(pts, color)


static func star_points(center: Vector2, outer_r: float, inner_r: float, points_count: int = 5, rot: float = -PI * 0.5) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := maxi(3, points_count)
	for i in range(n * 2):
		var ang := rot + float(i) * PI / float(n)
		var rr := outer_r if i % 2 == 0 else inner_r
		pts.append(center + Vector2(cos(ang), sin(ang)) * rr)
	return pts


static func make_card_style(bg: Color = GamePalette.COLOR_PANEL_BG, border: Color = GamePalette.COLOR_PANEL_EDGE, radius: int = 10, border_w: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.anti_aliasing = true
	return sb
