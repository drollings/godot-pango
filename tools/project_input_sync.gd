class_name ProjectInputSync
extends RefCounted

## Pure section splicing for project.godot [input]: managed action blocks
## are replaced from generated text, unmanaged blocks preserved, retired
## actions removed. Everything outside [input] is byte-preserved.

const RETIRED_ACTIONS: Array[String] = ["action_kick"]


static func managed_action_names() -> Array[String]:
	return ActionCatalog.all_actions()


static func _section_span(lines: Array) -> Array:
	var start: int = -1
	var end: int = lines.size()
	for i in range(lines.size()):
		var line: String = String(lines[i])
		if start < 0:
			if line.strip_edges() == "[input]":
				start = i
		elif line.begins_with("["):
			end = i
			break
	if start < 0:
		return []
	return [start, end]


static func parse_input_blocks(text: String) -> Dictionary:
	var out: Dictionary = {}
	var lines: PackedStringArray = text.split("\n")
	var span: Array = _section_span(lines)
	if span.is_empty():
		return out
	var start: int = int(span[0])
	var end: int = int(span[1])
	var i: int = start + 1
	while i < end:
		var line: String = lines[i]
		var eq: int = line.find("={")
		if eq > 0:
			var name: String = line.substr(0, eq).strip_edges()
			var block_lines: Array[String] = [line]
			i += 1
			while i < end:
				block_lines.append(lines[i])
				var done: bool = lines[i].strip_edges() == "}"
				i += 1
				if done:
					break
			out[name] = "\n".join(block_lines)
		else:
			i += 1
	return out


static func has_retired_actions(text: String) -> bool:
	var blocks: Dictionary = parse_input_blocks(text)
	for name in RETIRED_ACTIONS:
		if blocks.has(name):
			return true
	return false


static func splice_project_input_text(original_text: String, generated_text: String, managed_names: Array) -> String:
	var generated_blocks: Dictionary = parse_input_blocks(generated_text)
	var existing_blocks: Dictionary = parse_input_blocks(original_text)
	var lines: Array = original_text.split("\n")
	var span: Array = _section_span(lines)
	if span.is_empty():
		return original_text
	var start: int = int(span[0])
	var end: int = int(span[1])
	var managed: Array[String] = []
	for name in managed_names:
		managed.append(String(name))
	var preserved: Array[String] = []
	for name in existing_blocks.keys():
		var n: String = String(name)
		if managed.has(n) or RETIRED_ACTIONS.has(n):
			continue
		preserved.append(n)
	var section_lines: Array[String] = ["[input]", ""]
	for name in managed:
		if generated_blocks.has(name):
			for block_line in String(generated_blocks[name]).split("\n"):
				section_lines.append(block_line)
	for name in preserved:
		for block_line in String(existing_blocks[name]).split("\n"):
			section_lines.append(block_line)
	section_lines.append("")
	var out_lines: Array = []
	for i in range(start):
		out_lines.append(lines[i])
	out_lines.append_array(section_lines)
	for i in range(end, lines.size()):
		out_lines.append(lines[i])
	return "\n".join(out_lines)
