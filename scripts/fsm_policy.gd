class_name FSMPolicy
extends RefCounted

## Pure transition-validation policy for StateMachine. Production machines
## validate with these predicates before any field mutation; nested valid
## requests made during enter/exit are deferred FIFO with a finite cap.

const MAX_DEFERRED_TRANSITIONS := 64

enum Result {
	OK,
	INACTIVE,
	NO_CURRENT,
	UNKNOWN_KEY,
	SAME_KEY,
	QUEUE_OVERFLOW,
}


static func validate_transition(is_active: bool, has_current: bool, is_known: bool, is_same_key: bool) -> Result:
	if not is_active:
		return Result.INACTIVE
	if not has_current:
		return Result.NO_CURRENT
	if not is_known:
		return Result.UNKNOWN_KEY
	if is_same_key:
		return Result.SAME_KEY
	return Result.OK


static func validate_restart(is_active: bool, has_current: bool, is_known: bool) -> Result:
	if not is_active:
		return Result.INACTIVE
	if not has_current:
		return Result.NO_CURRENT
	if not is_known:
		return Result.UNKNOWN_KEY
	return Result.OK


static func would_overflow(queue_size: int) -> bool:
	return queue_size >= MAX_DEFERRED_TRANSITIONS
