class_name InputBindingService
extends RefCounted

## Shared InputMap keyboard-replacement helper. Replacing an action's
## keyboard events always preserves its non-keyboard (joypad) events.
## Invalid runtime rebind requests are rejected without touching InputMap.


static func ensure_action(action_name: String) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name, ActionCatalog.ACTION_DEADZONE)


static func replace_keyboard_events(action_name: String, keyboard_events: Array) -> void:
	ensure_action(action_name)
	var keep_non_key: Array[InputEvent] = []
	for ev in InputMap.action_get_events(action_name):
		if not (ev is InputEventKey):
			keep_non_key.append(ev)
	InputMap.action_erase_events(action_name)
	for ev in keep_non_key:
		InputMap.action_add_event(action_name, ev)
	for ev in keyboard_events:
		if ev is InputEventKey:
			InputMap.action_add_event(action_name, ev)


static func key_event_from_dict(entry: Dictionary) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.device = -1
	var physical_raw: Variant = entry["physical_keycode"] if entry.has("physical_keycode") else 0
	var keycode_raw: Variant = entry["keycode"] if entry.has("keycode") else 0
	ev.physical_keycode = int(physical_raw) as Key
	ev.keycode = int(keycode_raw) as Key
	return ev


static func try_rebind_action_key(action_name: String, ke: InputEventKey) -> bool:
	if ke == null:
		return false
	var pk: int = int(ke.physical_keycode)
	var kc: int = int(ke.keycode)
	if pk < 0 or kc < 0 or pk > ConfigPayloadSchema.MAX_KEYCODE or kc > ConfigPayloadSchema.MAX_KEYCODE:
		return false
	if pk <= 0 and kc <= 0:
		return false
	var new_ev := InputEventKey.new()
	new_ev.device = -1
	new_ev.physical_keycode = (pk if pk != 0 else kc) as Key
	new_ev.keycode = kc as Key
	replace_keyboard_events(action_name, [new_ev])
	return true
