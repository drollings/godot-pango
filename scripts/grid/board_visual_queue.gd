class_name BoardVisualQueue
extends RefCounted

## Coalesced visual-dirty queue for GridBoard: entity redraw requests,
## static board refreshes, and wall-shake layer transitions. The board
## wakes its _process only while process() reports remaining work.

var state: MatchState = null
var static_layer: BoardLayerNode = null
var shake_layer: BoardLayerNode = null
var outline_layer: BoardLayerNode = null

var _dirty_list: Array[CanvasItem] = []
var _static_refresh_pending: bool = false
var _last_shake_active: bool = false


func setup(p_state: MatchState, p_static: BoardLayerNode, p_shake: BoardLayerNode, p_outline: BoardLayerNode) -> void:
	state = p_state
	static_layer = p_static
	shake_layer = p_shake
	outline_layer = p_outline


func clear() -> void:
	_dirty_list.clear()


func request(node: CanvasItem, host: CanvasItem) -> void:
	if node == null or node == host:
		_static_refresh_pending = true
	elif is_instance_valid(node) and not _dirty_list.has(node):
		_dirty_list.append(node)


func process() -> bool:
	var shake_active: bool = state != null and state.wall_shake_time_left > 0.0
	if shake_active != _last_shake_active:
		_last_shake_active = shake_active
		if static_layer != null:
			static_layer.include_walls = not shake_active
			static_layer.queue_redraw()
		if shake_layer != null:
			shake_layer.queue_redraw()
	if _static_refresh_pending:
		_static_refresh_pending = false
		if static_layer != null:
			static_layer.include_walls = not shake_active
			static_layer.queue_redraw()
		if shake_layer != null:
			shake_layer.queue_redraw()
		if outline_layer != null:
			outline_layer.queue_redraw()
	if not _dirty_list.is_empty():
		var nodes: Array[CanvasItem] = _dirty_list.duplicate()
		_dirty_list.clear()
		for n in nodes:
			if is_instance_valid(n):
				n.queue_redraw()
	return _static_refresh_pending or not _dirty_list.is_empty()
