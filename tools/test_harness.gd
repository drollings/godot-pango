extends RefCounted

## Shared lightweight test harness for headless `godot --script` verification suites.

var passed: int = 0
var failed: int = 0
var failures: Array[String] = []
var _backup_files: Dictionary = {}


func expect(cond: bool, label: String) -> bool:
	if cond:
		passed += 1
		print("  OK   " + label)
	else:
		failed += 1
		failures.append(label)
		print("  FAIL " + label)
	return cond


func expect_eq(actual: Variant, expected: Variant, label: String) -> bool:
	if actual == expected:
		return expect(true, label)
	print("        expected: %s" % str(expected))
	print("        actual:   %s" % str(actual))
	return expect(false, label)


func expect_near(actual: float, expected: float, tol: float, label: String) -> bool:
	if absf(actual - expected) <= tol:
		return expect(true, label)
	print("        expected: %.5f ± %.5f" % [expected, tol])
	print("        actual:   %.5f" % actual)
	return expect(false, label)


func _tracked_paths() -> Array[String]:
	var gm_script := load("res://scripts/game_manager.gd") as GDScript
	var kb_path := str(gm_script.call("get_keybindings_config_path"))
	return ["user://save.cfg", "user://keybindings.cfg", "user://graphics.cfg", kb_path]


static func _to_abs(p: String) -> String:
	return ProjectSettings.globalize_path(p) if p.begins_with("user://") else p


func backup_user_files() -> void:
	_backup_files.clear()
	for p in _tracked_paths():
		var ap := _to_abs(p)
		if FileAccess.file_exists(ap):
			_backup_files[ap] = FileAccess.get_file_as_bytes(ap)
		else:
			_backup_files[ap] = null


func restore_user_files() -> void:
	for ap in _backup_files:
		var data = _backup_files[ap]
		var abs_p: String = str(ap)
		if data == null:
			if FileAccess.file_exists(abs_p):
				DirAccess.remove_absolute(abs_p)
		else:
			DirAccess.make_dir_recursive_absolute(abs_p.get_base_dir())
			var f := FileAccess.open(abs_p, FileAccess.WRITE)
			if f != null:
				f.store_buffer(data as PackedByteArray)
				f.close()
	# Clean up empty godot-pango config dir if tests created it from scratch.
	if _backup_files.size() > 0:
		var last_key: String = str(_backup_files.keys()[_backup_files.size() - 1])
		var d := last_key.get_base_dir()
		if DirAccess.dir_exists_absolute(d) and DirAccess.get_files_at(d).is_empty():
			DirAccess.remove_absolute(d)


func report(suite_name: String) -> int:
	print("==================================================")
	print("%s: %d passed, %d failed" % [suite_name, passed, failed])
	if failed > 0:
		print("FAILURES:")
		for f in failures:
			print("  - " + f)
	print("==================================================")
	return 0 if failed == 0 else 1


## Builds exact full-grid ASCII rows of size w x h with '#' outer WALL border and
## explicit interior cell placements (zero manual dot-counting).
static func make_layout(w: int, h: int, cells: Dictionary) -> PackedStringArray:
	var rows := PackedStringArray()
	for y in range(h):
		var line := ""
		for x in range(w):
			var ch := "#" if (x == 0 or y == 0 or x == w - 1 or y == h - 1) else "."
			var key := Vector2i(x, y)
			if cells.has(key):
				ch = str(cells[key])
			line += ch
		rows.append(line)
	return rows


## Independent BFS reachability over floor cells (treats hatch 'H' blocks as passable-after-hatch).
static func bfs_reachable(walls: PackedByteArray, blocks_arr: Array[Vector2i], diamonds: Array[Vector2i], hatch: Array[Vector2i], w: int, h: int, start: Vector2i) -> Dictionary:
	var seen: Dictionary = {start: true}
	var q: Array[Vector2i] = [start]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d in GameTuning.DIRS:
			var np := cur + d
			if np.x <= 0 or np.y <= 0 or np.x >= w - 1 or np.y >= h - 1 or seen.has(np):
				continue
			if walls[np.y * w + np.x] == 1 or diamonds.has(np):
				continue
			if blocks_arr.has(np) and not hatch.has(np):
				continue
			# Treat H cells as passable (they burst open on hatch).
			seen[np] = true
			q.append(np)
	return seen


## Canonical event signature strings shared by characterization/sync tests.
static func event_signatures(events: Array) -> Array[String]:
	var out: Array[String] = []
	for e in events:
		if e is InputEventKey:
			var ke := e as InputEventKey
			out.append("key:%d:%d" % [ke.physical_keycode, ke.keycode])
		elif e is InputEventJoypadButton:
			var jb := e as InputEventJoypadButton
			out.append("jb:%d" % jb.button_index)
		elif e is InputEventJoypadMotion:
			var jm := e as InputEventJoypadMotion
			out.append("ja:%d:%.2f" % [jm.axis, jm.axis_value])
	return out
