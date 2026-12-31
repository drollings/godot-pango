extends SceneTree

## Candidate FSM model calibrated against FSMPolicy before production wiring.
## The model implements the intended semantics (validate before mutation,
## FIFO deferred queue drained iteratively, finite cap) using only the pure
## policy predicates, so production can be diffed against it later.

var _cases: Array = []
var _failures: Array[String] = []


class CandidateModel:
	extends RefCounted
	var keys: Dictionary = {}
	var current_key: StringName = &""
	var active: bool = false
	var committed: Array[StringName] = []
	var queue: Array[StringName] = []
	var enter_hooks: Dictionary = {}
	var in_transition: bool = false
	var overflow_rejections: int = 0
	var last_result: int = FSMPolicy.Result.OK

	func register(key: StringName) -> void:
		keys[key] = true

	func initialize(start_key: StringName) -> void:
		active = true
		current_key = start_key

	func _run_enter(key: StringName) -> void:
		var hook: Variant = enter_hooks.get(key, null)
		if hook is Callable:
			(hook as Callable).call()

	func request(target: StringName) -> bool:
		if in_transition:
			if not active:
				last_result = FSMPolicy.Result.INACTIVE
				return false
			if not keys.has(target):
				last_result = FSMPolicy.Result.UNKNOWN_KEY
				return false
			if FSMPolicy.would_overflow(queue.size()):
				last_result = FSMPolicy.Result.QUEUE_OVERFLOW
				overflow_rejections += 1
				return false
			queue.append(target)
			last_result = FSMPolicy.Result.OK
			return true
		return try_transition(target)

	func try_transition(target: StringName) -> bool:
		var result: int = FSMPolicy.validate_transition(active, current_key != &"", keys.has(target), target == current_key)
		last_result = result
		if result != FSMPolicy.Result.OK:
			return false
		_commit(target)
		_drain()
		return true

	func restart_current() -> bool:
		var result: int = FSMPolicy.validate_restart(active, current_key != &"", keys.has(current_key))
		last_result = result
		if result != FSMPolicy.Result.OK:
			return false
		_commit(current_key)
		_drain()
		return true

	func _commit(target: StringName) -> void:
		in_transition = true
		current_key = target
		committed.append(target)
		_run_enter(target)
		in_transition = false

	func _drain() -> void:
		var nested_commits: int = 0
		while not queue.is_empty():
			nested_commits += 1
			if nested_commits > FSMPolicy.MAX_DEFERRED_TRANSITIONS:
				overflow_rejections += 1
				queue.clear()
				break
			var next_target: StringName = queue.pop_front()
			var result: int = FSMPolicy.validate_transition(active, current_key != &"", keys.has(next_target), next_target == current_key)
			last_result = result
			if result == FSMPolicy.Result.OK:
				_commit(next_target)


class RecordingState:
	extends State
	var enter_targets: Array[StringName] = []

	func enter() -> void:
		for target in enter_targets:
			finished.emit(target)


func _initialize() -> void:
	call_deferred("_run")


func _add_case(case_id: String, expected_fire: bool, fired: bool) -> void:
	(
		_cases
		. append(
			{
				"check": "fsm_transition_policy",
				"axis": "TC-EXACT-CONTRACT",
				"case_id": case_id,
				"expected_fire": expected_fire,
				"fired": fired,
			}
		)
	)
	if fired != expected_fire:
		_failures.append("%s expected_fire=%s fired=%s" % [case_id, str(expected_fire), str(fired)])


func _production_machine(state_names: Array[StringName], ai: bool = false) -> Dictionary:
	var fsm: StateMachine = AIStateMachine.new() if ai else StateMachine.new()
	fsm.self_driven = false
	var states: Dictionary = {}
	for state_name in state_names:
		var node := RecordingState.new()
		node.name = state_name
		fsm.add_child(node)
		states[state_name] = node
	root.add_child(fsm)
	return {"fsm": fsm, "states": states}


func _free_production_machine(bundle: Dictionary) -> void:
	var fsm: StateMachine = bundle["fsm"]
	if is_instance_valid(fsm):
		if fsm.get_parent() != null:
			fsm.get_parent().remove_child(fsm)
		fsm.free()


func _production_cases() -> void:
	# Valid distinct + sequential transitions on the production machine.
	var b1 := _production_machine([&"alpha", &"beta", &"gamma"])
	var f1: StateMachine = b1["fsm"]
	f1.initialize(&"alpha")
	_add_case("prod_valid_distinct", false, not f1.try_transition_to(&"beta"))
	_add_case("prod_valid_sequential", false, not (f1.try_transition_to(&"gamma") and f1.try_transition_to(&"alpha")))
	# Restart emits and stays.
	_add_case("prod_valid_restart", false, not f1.restart_current_state())
	_free_production_machine(b1)
	# Nested chain drains FIFO.
	var b2 := _production_machine([&"alpha", &"beta", &"gamma", &"delta"])
	var f2: StateMachine = b2["fsm"]
	var s2: Dictionary = b2["states"]
	f2.initialize(&"alpha")
	(s2[&"beta"] as RecordingState).enter_targets = [&"gamma"]
	(s2[&"gamma"] as RecordingState).enter_targets = [&"delta"]
	var chain_ok: bool = f2.try_transition_to(&"beta") and f2.current_key == &"delta"
	_add_case("prod_valid_nested_chain", false, not chain_ok)
	_free_production_machine(b2)
	# Rejected requests mutate nothing (plain machine).
	var b3 := _production_machine([&"alpha", &"beta"])
	var f3: StateMachine = b3["fsm"]
	f3.initialize(&"alpha")
	var unknown_fired: bool = not f3.try_transition_to(&"missing")
	var same_fired: bool = not f3.try_transition_to(&"alpha")
	f3.set_active(false)
	var inactive_fired: bool = not f3.try_transition_to(&"beta")
	f3.set_active(true)
	_add_case("prod_bad_unknown", true, unknown_fired and f3.current_key == &"alpha")
	_add_case("prod_bad_same_key", true, same_fired and f3.current_key == &"alpha")
	_add_case("prod_bad_inactive", true, inactive_fired and f3.current_key == &"alpha")
	_free_production_machine(b3)
	# AI machine rejected transitions preserve mode fields.
	var b4 := _production_machine([&"alpha", &"beta"], true)
	var f4: AIStateMachine = b4["fsm"]
	f4.initialize(&"alpha")
	f4.state_elapsed = 1.3
	f4.min_state_time = 0.4
	f4.speed_mult = 1.7
	f4.steering_mode = &"chase"
	f4.can_move = false
	var rej_unknown: bool = not f4.try_transition_to(&"missing")
	var rej_same: bool = not f4.try_transition_to(&"alpha")
	f4.set_active(false)
	var rej_inactive: bool = not f4.try_transition_to(&"beta")
	f4.set_active(true)
	var preserved: bool = f4.state_elapsed == 1.3 and f4.min_state_time == 0.4 and f4.speed_mult == 1.7 and f4.steering_mode == &"chase" and not f4.can_move
	_add_case("prod_bad_ai_fields_preserved", true, rej_unknown and rej_same and rej_inactive and preserved)
	_free_production_machine(b4)
	# Storm terminates bounded by the deferred cap.
	var b5 := _production_machine([&"loop_a", &"loop_b"])
	var f5: StateMachine = b5["fsm"]
	var s5: Dictionary = b5["states"]
	f5.initialize(&"loop_a")
	(s5[&"loop_a"] as RecordingState).enter_targets = [&"loop_b"]
	(s5[&"loop_b"] as RecordingState).enter_targets = [&"loop_a"]
	var storm_count: Array[int] = [0]
	f5.state_changed.connect(func(_s: State) -> void: storm_count[0] += 1)
	f5.try_transition_to(&"loop_b")
	_add_case("prod_bad_storm_overflow", true, storm_count[0] >= FSMPolicy.MAX_DEFERRED_TRANSITIONS and storm_count[0] <= FSMPolicy.MAX_DEFERRED_TRANSITIONS + 2)
	_free_production_machine(b5)


func _model_with(keys: Array[StringName]) -> CandidateModel:
	var model := CandidateModel.new()
	for k in keys:
		model.register(k)
	model.initialize(keys[0])
	return model


func _run() -> void:
	if OS.get_environment("FSM_POLICY_MODE") == "production":
		_production_cases()
	else:
		_control_cases()
		_bad_cases()
	var out_path: String = OS.get_environment("FSM_POLICY_CASES_OUT")
	if out_path == "":
		out_path = "user://fsm_policy_cases.json"
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("calibrate_fsm_policy: cannot open cases output " + out_path)
		quit(1)
		return
	f.store_string(JSON.stringify(_cases))
	f.close()
	print("fsm policy cases: %d generated, %d mismatches" % [_cases.size(), _failures.size()])
	for failure in _failures:
		print("  MISMATCH " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _control_cases() -> void:
	var keys: Array[StringName] = [&"alpha", &"beta", &"gamma"]
	var m1 := _model_with(keys)
	_add_case("valid_distinct", false, not m1.try_transition(&"beta"))
	_add_case("valid_restart", false, not m1.restart_current())
	var m2 := _model_with(keys)
	m2.try_transition(&"beta")
	m2.try_transition(&"gamma")
	m2.try_transition(&"alpha")
	_add_case("valid_sequential", false, m2.committed != [&"beta", &"gamma", &"alpha"])
	for chain_len in [1, 4, 16]:
		var chain_keys: Array[StringName] = []
		for i in range(chain_len + 1):
			chain_keys.append(StringName("s%d" % i))
		var model := _model_with(chain_keys)
		for i in range(chain_len):
			var from_key: StringName = chain_keys[i]
			var to_key: StringName = chain_keys[i + 1]
			model.enter_hooks[from_key] = Callable(model, "request").bind(to_key)
		var accepted: bool = model.try_transition(chain_keys[1])
		# Enter hooks of intermediate states were registered for keys s1..; the
		# first hop is explicit, nested hops chain through hooks.
		_add_case("valid_nested_chain_%d" % chain_len, false, not accepted or model.overflow_rejections > 0)


func _bad_cases() -> void:
	var keys: Array[StringName] = [&"alpha", &"beta", &"gamma"]
	var inactive := _model_with(keys)
	inactive.active = false
	var before_inactive: StringName = inactive.current_key
	var fired_inactive: bool = not inactive.try_transition(&"beta")
	_add_case("bad_inactive", true, fired_inactive and inactive.current_key == before_inactive and inactive.committed.is_empty())
	var unknown := _model_with(keys)
	var fired_unknown: bool = not unknown.try_transition(&"delta")
	_add_case("bad_unknown", true, fired_unknown and unknown.committed.is_empty())
	var same := _model_with(keys)
	var fired_same: bool = not same.try_transition(&"alpha")
	_add_case("bad_same_key", true, fired_same and same.committed.is_empty())
	# Ping-pong enter hooks exceed the deferred cap and must terminate.
	var cycle := _model_with([&"ping", &"pong"])
	cycle.enter_hooks[&"ping"] = Callable(cycle, "request").bind(&"pong")
	cycle.enter_hooks[&"pong"] = Callable(cycle, "request").bind(&"ping")
	cycle.try_transition(&"pong")
	_add_case("bad_nested_cycle_overflow", true, cycle.overflow_rejections > 0)
	# Storm: one enter requests 1000 transitions; queue caps at 64.
	var storm := _model_with(keys)
	storm.enter_hooks[&"beta"] = func() -> void:
		for i in range(1000):
			storm.request(&"gamma" if i % 2 == 0 else &"alpha")
	storm.try_transition(&"beta")
	_add_case("bad_reentrant_storm", true, storm.overflow_rejections > 0)
