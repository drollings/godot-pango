class_name ActionCatalog
extends RefCounted

## Single source of truth for input action identity, display labels, bindable
## flags, and default keyboard/joypad event factories.

const ACTION_DEADZONE := 0.35

const ENTRIES: Array[Dictionary] = [
	{
		"id": "move_up",
		"label": "Move Up",
		"bindable": true,
		"defaults":
		[
			{"kind": "key", "code": KEY_UP},
			{"kind": "key", "code": KEY_W},
			{"kind": "joy_button", "code": JOY_BUTTON_DPAD_UP},
			{"kind": "joy_axis", "axis": JOY_AXIS_LEFT_Y, "value": -1.0},
		],
	},
	{
		"id": "move_down",
		"label": "Move Down",
		"bindable": true,
		"defaults":
		[
			{"kind": "key", "code": KEY_DOWN},
			{"kind": "key", "code": KEY_S},
			{"kind": "joy_button", "code": JOY_BUTTON_DPAD_DOWN},
			{"kind": "joy_axis", "axis": JOY_AXIS_LEFT_Y, "value": 1.0},
		],
	},
	{
		"id": "move_left",
		"label": "Move Left",
		"bindable": true,
		"defaults":
		[
			{"kind": "key", "code": KEY_LEFT},
			{"kind": "key", "code": KEY_A},
			{"kind": "joy_button", "code": JOY_BUTTON_DPAD_LEFT},
			{"kind": "joy_axis", "axis": JOY_AXIS_LEFT_X, "value": -1.0},
		],
	},
	{
		"id": "move_right",
		"label": "Move Right",
		"bindable": true,
		"defaults":
		[
			{"kind": "key", "code": KEY_RIGHT},
			{"kind": "key", "code": KEY_D},
			{"kind": "joy_button", "code": JOY_BUTTON_DPAD_RIGHT},
			{"kind": "joy_axis", "axis": JOY_AXIS_LEFT_X, "value": 1.0},
		],
	},
	{
		"id": "action_peck",
		"label": "Peck Block",
		"bindable": true,
		"defaults":
		[
			{"kind": "key", "code": KEY_SPACE},
			{"kind": "key", "code": KEY_Z},
			{"kind": "key", "code": KEY_X},
			{"kind": "joy_button", "code": JOY_BUTTON_A},
			{"kind": "joy_button", "code": JOY_BUTTON_X},
		],
	},
	{
		"id": "pause",
		"label": "Pause",
		"bindable": false,
		"defaults":
		[
			{"kind": "key", "code": KEY_P},
			{"kind": "key", "code": KEY_ESCAPE},
			{"kind": "joy_button", "code": JOY_BUTTON_START},
		],
	},
	{
		"id": "restart",
		"label": "Restart",
		"bindable": false,
		"defaults":
		[
			{"kind": "key", "code": KEY_R},
		],
	},
]


static func all_actions() -> Array[String]:
	var out: Array[String] = []
	for row in ENTRIES:
		out.append(String(row["id"]))
	return out


static func bindable_actions() -> Array[String]:
	var out: Array[String] = []
	for row in ENTRIES:
		if bool(row["bindable"]):
			out.append(String(row["id"]))
	return out


static func _row_for(action: String) -> Dictionary:
	for row in ENTRIES:
		if String(row["id"]) == action:
			return row
	return {}


static func label_for(action: String) -> String:
	var row := _row_for(action)
	if row.is_empty():
		return action.trim_prefix("action_").to_upper()
	return String(row["label"])


static func is_bindable(action: String) -> bool:
	var row := _row_for(action)
	return not row.is_empty() and bool(row["bindable"])


static func default_events_for(action: String) -> Array:
	var row := _row_for(action)
	if row.is_empty():
		return []
	var out: Array = []
	for spec in row["defaults"]:
		var d: Dictionary = spec as Dictionary
		match String(d["kind"]):
			"key":
				var ke := InputEventKey.new()
				ke.device = -1
				ke.physical_keycode = int(d["code"]) as Key
				out.append(ke)
			"joy_button":
				var jb := InputEventJoypadButton.new()
				jb.device = -1
				jb.button_index = int(d["code"]) as JoyButton
				out.append(jb)
			"joy_axis":
				var jm := InputEventJoypadMotion.new()
				jm.device = -1
				jm.axis = int(d["axis"]) as JoyAxis
				jm.axis_value = float(d["value"])
				out.append(jm)
	return out
